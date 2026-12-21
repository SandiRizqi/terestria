import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/field_type_info.dart';
import '../models/form_field_model.dart';
import '../theme/app_theme.dart';
import '../utils/field_values.dart'
    show
        defaultValueIssue,
        formatNumber,
        multiselectSeparator,
        normalizeDefaultValue,
        parseLocaleNumber;
import 'form_inputs/default_value_editor.dart';
import 'common/modal_parts.dart';

class FormFieldBuilderDialog extends StatefulWidget {
  final FormFieldModel? field;
  final List<FormFieldModel>? existingFields; // untuk cek field photo yang sudah ada

  /// Field bagian kombinasi unik project: selalu wajib diisi.
  final bool lockRequired;

  const FormFieldBuilderDialog({
    Key? key, 
    this.field,
    this.existingFields,
    this.lockRequired = false,
  }) : super(key: key);

  @override
  State<FormFieldBuilderDialog> createState() => _FormFieldBuilderDialogState();
}

class _FormFieldBuilderDialogState extends State<FormFieldBuilderDialog> {
  final _formKey = GlobalKey<FormState>();
  final _labelController = TextEditingController();
  final _optionsController = TextEditingController();
  final _minController = TextEditingController();
  final _maxController = TextEditingController();
  final _unitController = TextEditingController();
  late final String _id = widget.field?.id ?? const Uuid().v4();

  FieldType _selectedType = FieldType.text;
  bool _isRequired = false;
  int _minPhotos = 0;
  int _maxPhotos = 1;

  /// Nilai default mentah dari [DefaultValueEditor]; dinormalkan saat simpan.
  String? _defaultValue;

  @override
  void initState() {
    super.initState();
    if (widget.field != null) {
      _labelController.text = widget.field!.label;
      _selectedType = widget.field!.type;
      _isRequired = widget.field!.required || widget.lockRequired;
      _minPhotos = widget.field!.minPhotos ?? 0;
      _maxPhotos = widget.field!.maxPhotos ?? 1;
      if (widget.field!.options != null) {
        _optionsController.text = widget.field!.options!.join('\n');
      }
      final min = widget.field!.min, max = widget.field!.max;
      if (min != null) _minController.text = formatNumber(min);
      if (max != null) _maxController.text = formatNumber(max);
      _unitController.text = widget.field!.unit ?? '';
      _defaultValue = widget.field!.defaultValue;
    } else {
      // Untuk field baru, jika type photo maka set label default
      if (_selectedType == FieldType.photo) {
        _labelController.text = 'Photo';
      }
    }
  }

  @override
  void dispose() {
    _labelController.dispose();
    _optionsController.dispose();
    _minController.dispose();
    _maxController.dispose();
    _unitController.dispose();
    super.dispose();
  }

  bool get _isNumeric =>
      _selectedType == FieldType.number || _selectedType == FieldType.decimal;

  /// Batas dari isian min/maks; kosong = tanpa batas.
  double? _limit(TextEditingController controller) =>
      parseLocaleNumber(controller.text);

  String? _limitIssue(String? value) {
    final text = value?.trim() ?? '';
    return text.isEmpty || parseLocaleNumber(text) != null
        ? null
        : 'Not a number';
  }

  bool get _hasOptions =>
      _selectedType == FieldType.dropdown ||
      _selectedType == FieldType.multiselect;

  /// Satu opsi per baris; baris kosong diabaikan, spasi di tepi dibuang.
  List<String> get _options => [
        for (final line in _optionsController.text.split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];

  /// Opsi minimal satu dan unik (huruf besar/kecil diabaikan); opsi pilihan
  /// ganda tanpa `;` karena `;` pemisah nilai yang tersimpan.
  String? _optionsIssue() {
    final options = _options;
    if (options.isEmpty) return 'Please enter at least one option';
    if (_selectedType == FieldType.multiselect) {
      for (final option in options) {
        if (option.contains(multiselectSeparator)) {
          return 'Options cannot contain ";". It separates the chosen '
              'values ("$option")';
        }
      }
    }
    final seen = <String>{};
    for (final option in options) {
      if (!seen.add(option.toLowerCase())) {
        return '"$option" is listed twice (letter case is ignored)';
      }
    }
    return null;
  }

  /// Field dari isian dialog saat ini, dengan [defaultValue] yang diberikan.
  FormFieldModel _buildField(String? defaultValue) {
    final original = widget.field;
    final sameType = original != null && original.type == _selectedType;
    final unit = _unitController.text.trim();
    return FormFieldModel(
      id: _id,
      label: _labelController.text,
      type: _selectedType,
      required: _isRequired || widget.lockRequired,
      options: _hasOptions ? _options : null,
      minPhotos: _selectedType == FieldType.photo ? _minPhotos : null,
      maxPhotos: _selectedType == FieldType.photo ? _maxPhotos : null,
      defaultValue: defaultValue,
      min: _isNumeric ? _limit(_minController) : null,
      max: _isNumeric ? _limit(_maxController) : null,
      unit: _isNumeric && unit.isNotEmpty ? unit : null,
      // Tipe yang tak dikenal app ini tetap dikirim dengan nama aslinya,
      // kecuali user memilih tipe lain.
      unknownTypeName: sameType ? original.unknownTypeName : null,
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final defaultValue = _selectedType == FieldType.photo
        ? null
        : normalizeDefaultValue(_buildField(_defaultValue));
    Navigator.pop(context, _buildField(defaultValue));
  }

  @override
  Widget build(BuildContext context) {
    return AppAlertDialog(
      title: Text(widget.field == null ? 'Add Form Field' : 'Edit Form Field'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Label
              TextFormField(
                controller: _labelController,
                enabled: _selectedType != FieldType.photo, // Disable untuk photo field
                decoration: InputDecoration(
                  labelText: 'Field Label',
                  border: const OutlineInputBorder(),
                  filled: _selectedType == FieldType.photo,
                  fillColor: _selectedType == FieldType.photo ? AppTheme.inputBackground : null,
                  helperText: _selectedType == FieldType.photo ? 'Photo field label is fixed to "Photo"' : null,
                  helperStyle: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                ),
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter a label';
                  }
                  return null;
                },
              ),
              const SizedBox(height: AppTheme.spacingMedium),

              // Field Type
              DropdownButtonFormField<FieldType>(
                value: _selectedType,
                // Lebar mengikuti kolom (bukan item terlebar): nama tipe
                // yang panjang tidak meluber di layar 360 dp.
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Field Type',
                  border: OutlineInputBorder(),
                ),
                items: [for (final info in fieldTypeInfos) info.type]
                    .map((type) {
                  final displayName = fieldTypeInfo(type).label;
                  bool isDisabled = false;

                  if (type == FieldType.photo) {
                    // Disable photo option jika sudah ada photo field dan ini bukan edit field photo
                    if (widget.existingFields != null) {
                      final hasPhotoField = widget.existingFields!.any((f) =>
                        f.type == FieldType.photo && f.id != widget.field?.id
                      );
                      isDisabled = hasPhotoField;
                    }
                  }

                  return DropdownMenuItem(
                    value: type,
                    enabled: !isDisabled,
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            displayName,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDisabled ? AppTheme.textSecondary : null,
                            ),
                          ),
                        ),
                        if (isDisabled) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.lock,
                            size: 16,
                            color: AppTheme.textSecondary,
                          ),
                        ],
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  setState(() {
                    if (value != _selectedType) _defaultValue = null;
                    _selectedType = value!;
                    // Auto set label ke "Photo" jika photo type dipilih
                    if (_selectedType == FieldType.photo) {
                      _labelController.text = 'Photo';
                    }
                  });
                },
              ),
              if (widget.field?.isUnknownType == true &&
                  _selectedType == widget.field!.type) ...[
                const SizedBox(height: 6),
                Text(
                  'This field uses the type "${widget.field!.unknownTypeName}", '
                  'which this app version does not support. It is shown as text '
                  'and kept as is unless you pick another type.',
                  style: TextStyle(fontSize: 12, color: AppTheme.warningText),
                ),
              ],
              const SizedBox(height: AppTheme.spacingMedium),

              // Opsi: dropdown & pilihan ganda
              if (_hasOptions) ...[
                TextFormField(
                  controller: _optionsController,
                  decoration: const InputDecoration(
                    labelText: 'Options (one per line)',
                    border: OutlineInputBorder(),
                    hintText: 'Option 1\nOption 2\nOption 3',
                    errorMaxLines: 3,
                  ),
                  maxLines: 5,
                  validator: (_) => _optionsIssue(),
                  // Pilihan default mengikuti daftar opsi.
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: AppTheme.spacingMedium),
              ],

              // Batas & satuan: angka/desimal
              if (_isNumeric) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _minController,
                        decoration: const InputDecoration(
                          labelText: 'Min',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            signed: true, decimal: true),
                        validator: _limitIssue,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _maxController,
                        decoration: const InputDecoration(
                          labelText: 'Max',
                          border: OutlineInputBorder(),
                          errorMaxLines: 3,
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                            signed: true, decimal: true),
                        validator: (value) {
                          final issue = _limitIssue(value);
                          if (issue != null) return issue;
                          final min = _limit(_minController);
                          final max = _limit(_maxController);
                          return min != null && max != null && min > max
                              ? 'Must not be less than Min'
                              : null;
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppTheme.spacingMedium),
                TextFormField(
                  controller: _unitController,
                  maxLength: 10,
                  decoration: const InputDecoration(
                    labelText: 'Unit',
                    hintText: 'e.g. cm',
                    helperText: 'Display only. Values stay plain numbers',
                    helperMaxLines: 2,
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMedium),
              ],

              // Min/Max Photos (only for photo field)
              if (_selectedType == FieldType.photo) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.photo_library, size: 18, color: AppTheme.infoText),
                          const SizedBox(width: 8),
                          Text(
                            'Photo Requirements',
                            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: AppTheme.infoText,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Minimum Photos: $_minPhotos',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Slider(
                        value: _minPhotos.toDouble(),
                        min: 0,
                        max: _maxPhotos.toDouble(),
                        divisions: _maxPhotos,
                        label: _minPhotos == 0 ? 'Optional' : _minPhotos.toString(),
                        onChanged: (value) {
                          setState(() => _minPhotos = value.toInt());
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Maximum Photos: $_maxPhotos',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Slider(
                        value: _maxPhotos.toDouble(),
                        min: 1,
                        max: 10,
                        divisions: 9,
                        label: _maxPhotos.toString(),
                        onChanged: (value) {
                          final newMax = value.toInt();
                          setState(() {
                            _maxPhotos = newMax;
                            // Ensure min doesn't exceed max
                            if (_minPhotos > newMax) {
                              _minPhotos = newMax;
                            }
                          });
                        },
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryBlue.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.info_outline, size: 16, color: AppTheme.infoText),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _minPhotos == 0
                                    ? 'Photos are optional (0-$_maxPhotos)'
                                    : _minPhotos == _maxPhotos
                                        ? 'Exactly $_minPhotos photo${_minPhotos > 1 ? "s" : ""} required'
                                        : 'Required: $_minPhotos-$_maxPhotos photos',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.infoText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppTheme.spacingMedium),
              ],

              if (_selectedType != FieldType.photo) ...[
                DefaultValueEditor(
                  // Tipe diganti → isian default mulai kosong lagi.
                  key: ValueKey(_selectedType),
                  type: _selectedType,
                  options: {..._options}.toList(),
                  initialValue: _defaultValue,
                  onChanged: (value) => _defaultValue = value,
                  validator: (value) {
                    final issue = defaultValueIssue(_buildField(value));
                    return issue == null ? null : 'Default $issue';
                  },
                ),
                const SizedBox(height: AppTheme.spacingSmall),
              ],

              // Required checkbox
              CheckboxListTile(
                title: const Text('Required Field'),
                subtitle: widget.lockRequired
                    ? const Text('Part of the unique combination')
                    : null,
                value: _isRequired || widget.lockRequired,
                onChanged: widget.lockRequired
                    ? null
                    : (value) {
                        setState(() => _isRequired = value ?? false);
                      },
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _save,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
