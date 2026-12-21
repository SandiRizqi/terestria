import '../../models/form_field_model.dart';

/// Satu masalah kecocokan. [label] kosong = menyangkut project, bukan satu field.
class CompatIssue {
  const CompatIssue(this.code, this.label, this.message);

  final String code;
  final String label;
  final String message;

  static CompatIssue? fromJson(Object? json) => json is! Map
      ? null
      : CompatIssue('${json['code'] ?? ''}', '${json['label'] ?? ''}', '${json['message'] ?? ''}');

  Map<String, String> toJson() => {'code': code, 'label': label, 'message': message};

  /// Perbaikannya mengganti nama field yang sudah ada, jadi isi titik lama tetap di nama lama.
  bool get isRename => code == 'field_missing' && message.startsWith('Rename ');
}

/// [errors] memblokir; [warnings] hanya ditampilkan.
class GroupCompat {
  const GroupCompat(this.errors, this.warnings);

  final List<CompatIssue> errors;
  final List<CompatIssue> warnings;

  bool get fits => errors.isEmpty;
}

const _typeNames = {
  FieldType.text: 'Text',
  FieldType.textarea: 'Long text',
  FieldType.number: 'Number',
  FieldType.decimal: 'Decimal',
  FieldType.date: 'Date',
  FieldType.time: 'Time',
  FieldType.datetime: 'Date & time',
  FieldType.dropdown: 'Dropdown',
  FieldType.multiselect: 'Multiple choice',
  FieldType.checkbox: 'Checkbox',
  FieldType.rating: 'Rating',
  FieldType.photo: 'Photo',
};

String _typeName(Object? type) {
  for (final e in _typeNames.entries) {
    if (e.key.name == type) return e.value;
  }
  return type == null || type == '' ? 'unknown' : '$type';
}

List<Map> _namedFields(Object? value) {
  final list = value is Map ? value['formFields'] : value;
  return [
    if (list is List)
      for (final f in list)
        if (f is Map && f['label'] is String && (f['label'] as String).trim().isNotEmpty) f,
  ];
}

String _similar(String label) => label.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

List<String> _options(Map field) =>
    [if (field['options'] is List) for (final o in field['options'] as List) '$o'];

CompatIssue _missing(Map wanted, Map? near) {
  final label = wanted['label'] as String;
  final type = _typeName(wanted['type']);
  if (near == null) {
    return CompatIssue('field_missing', label, 'Add a $type field named "$label".');
  }
  final also = near['type'] == wanted['type'] ? '' : ' and change its type to $type';
  return CompatIssue('field_missing', label, 'Rename "${near['label']}" to "$label"$also.');
}

/// Kecocokan form project dengan format group. Salinan `mobile/group_compat.py` di server untuk
/// umpan balik offline; server tetap yang menentukan. Label dan pilihan dibandingkan persis karena
/// isi record memakai label sebagai kunci.
GroupCompat checkGroupCompat({
  required Object? template,
  required String groupGeometry,
  required String projectGeometry,
  required Object? formFields,
}) {
  final wantedFields = _namedFields(template);
  if (wantedFields.isEmpty) {
    return const GroupCompat([
      CompatIssue('no_template', '',
          'This group has no form format yet. Ask an admin to set it up.'),
    ], []);
  }
  final errors = <CompatIssue>[];
  final warnings = <CompatIssue>[];
  if (groupGeometry != projectGeometry) {
    errors.add(CompatIssue(
        'geometry_mismatch',
        '',
        'This group needs ${_capitalize(groupGeometry)} projects. '
            'This project is ${_capitalize(projectGeometry)}.'));
  }

  final fields = _namedFields(formFields);
  final wantedLabels = {for (final f in wantedFields) f['label'] as String};
  final renamed = <String>{};
  for (final wanted in wantedFields) {
    final label = wanted['label'] as String;
    final type = wanted['type'];
    final sameLabel = fields.where((f) => f['label'] == label).toList();
    if (sameLabel.isEmpty) {
      final near = fields
          .where((f) =>
              !wantedLabels.contains(f['label']) && _similar(f['label']) == _similar(label))
          .firstOrNull;
      if (near != null) renamed.add(near['label'] as String);
      errors.add(_missing(wanted, near));
      continue;
    }
    final field = sameLabel.where((f) => f['type'] == type).firstOrNull;
    if (field == null) {
      errors.add(CompatIssue('field_type_mismatch', label,
          'Change "$label" from ${_typeName(sameLabel.first['type'])} to ${_typeName(type)}.'));
      continue;
    }
    final allowed = _options(wanted);
    if ((type == 'dropdown' || type == 'multiselect') && allowed.isNotEmpty) {
      final extra = _options(field).where((o) => !allowed.contains(o)).toList();
      if (extra.isNotEmpty) {
        errors.add(CompatIssue('extra_options', label,
            'Remove these options from "$label": ${extra.join(', ')}.'));
      }
    }
    if (wanted['required'] == true && field['required'] != true) {
      warnings.add(CompatIssue('not_required', label,
          '"$label" is required in this group but optional in this project.'));
    }
  }

  for (final field in fields) {
    final label = field['label'] as String;
    // Foto tidak menjadi kolom di tabel group.
    if (!wantedLabels.contains(label) && !renamed.contains(label) && field['type'] != 'photo') {
      warnings.add(CompatIssue('extra_field', label,
          '"$label" is not in the group format. It becomes an extra column in the group table.'));
    }
  }
  return GroupCompat(errors, warnings);
}
