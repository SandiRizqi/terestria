import 'json_parse.dart';

/// Status penugasan dari server (gis-backend tasks/spec-assignments.md §3).
enum AssignmentStatus { active, paused, completed, cancelled }

/// Status target. [sending] hanya ada di HP: sudah direkam di sini, belum sampai ke server.
enum TargetStatus { todo, sending, submitted, rejected, approved, reportedElsewhere }

T? _named<T extends Enum>(List<T> values, Object? name) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return null;
}

/// Tugas dari admin. Tanggal disimpan sebagai `YYYY-MM-DD` karena artinya hari WIB, bukan waktu.
class Assignment {
  const Assignment({
    required this.id,
    required this.name,
    required this.projectId,
    required this.status,
    this.kind = '',
    this.instructions = '',
    this.companyName = '',
    this.contextLabel = '',
    this.codeField = '',
    this.startsOn,
    this.dueOn,
    this.autoClose = false,
    this.maxDistance = defaultMaxDistance,
    this.counts = const {},
  });

  final String id;
  final String name;
  final String projectId;

  /// Status menurut server saat terakhir diambil; pakai `currentStatus` untuk menilainya sekarang.
  final AssignmentStatus status;
  final String kind;
  final String instructions;
  final String companyName;
  final String contextLabel;

  /// Label isian form yang berisi kode target. Terisi dan terkunci saat merekam dari target.
  final String codeField;
  final String? startsOn;
  final String? dueOn;
  final bool autoClose;

  /// Batas server lama yang belum mengirimnya, dalam meter.
  static const defaultMaxDistance = 30;

  /// Jarak terjauh (meter) dari target untuk bisa membuka form.
  final int maxDistance;
  final Map<TargetStatus, int> counts;

  static TargetStatus targetStatus(Object? name) => name == 'reported_elsewhere'
      ? TargetStatus.reportedElsewhere
      : _named(TargetStatus.values, name) ?? TargetStatus.todo;

  /// Status yang tidak dikenal (server lebih baru) dianggap dijeda: terlihat, tapi tidak bisa
  /// direkam.
  factory Assignment.fromJson(Map<String, dynamic> json) {
    final id = parseString(json['id']), project = parseString(json['projectId']);
    if (id == null || project == null) throw const FormatException('Assignment without id');
    final counts = json['counts'];
    return Assignment(
      id: id,
      name: parseString(json['name']) ?? 'Assignment',
      projectId: project,
      status: _named(AssignmentStatus.values, json['status']) ?? AssignmentStatus.paused,
      kind: parseString(json['kind']) ?? '',
      instructions: parseString(json['instructions']) ?? '',
      companyName: parseString(json['companyName']) ?? '',
      contextLabel: parseString(json['contextLabel']) ?? '',
      codeField: parseString(json['codeField']) ?? '',
      startsOn: parseString(json['startsOn']),
      dueOn: parseString(json['dueOn']),
      autoClose: parseBool(json['autoClose']),
      maxDistance: parseInt(json['maxDistance']) ?? defaultMaxDistance,
      counts: {
        if (counts is Map)
          for (final e in counts.entries) targetStatus(e.key): parseInt(e.value) ?? 0,
      },
    );
  }
}

class AssignmentTarget {
  const AssignmentTarget({
    required this.id,
    required this.code,
    this.label = '',
    this.info = const {},
    this.latitude,
    this.longitude,
    this.status = TargetStatus.todo,
    this.doneBy,
    this.assigneeName,
    this.cancelled = false,
  });

  final String id;
  final String code;
  final String label;
  final Map<String, dynamic> info;
  final double? latitude;
  final double? longitude;
  final TargetStatus status;

  /// Username yang terakhir merekam target ini.
  final String? doneBy;

  /// Username yang ditunjuk; null = siapa saja di tugas ini.
  final String? assigneeName;
  final bool cancelled;

  bool get hasPosition => latitude != null && longitude != null;

  factory AssignmentTarget.fromJson(Map<String, dynamic> json) {
    final id = parseString(json['id']), code = parseString(json['code']);
    if (id == null || code == null) throw const FormatException('Target without id or code');
    final info = json['info'];
    return AssignmentTarget(
      id: id,
      code: code,
      label: parseString(json['label']) ?? '',
      info: info is Map ? Map<String, dynamic>.from(info) : const {},
      latitude: parseDouble(json['latitude']),
      longitude: parseDouble(json['longitude']),
      status: Assignment.targetStatus(json['status']),
      doneBy: parseString(json['doneBy']),
      assigneeName: parseString(json['assigneeName']),
      cancelled: parseBool(json['cancelled']),
    );
  }

  AssignmentTarget withStatus(TargetStatus status, {String? doneBy}) => AssignmentTarget(
        id: id,
        code: code,
        label: label,
        info: info,
        latitude: latitude,
        longitude: longitude,
        status: status,
        doneBy: doneBy ?? this.doneBy,
        assigneeName: assigneeName,
        cancelled: cancelled,
      );
}

/// Target yang sedang direkam lewat form project-nya.
class RecordTarget {
  const RecordTarget(this.target, this.codeField,
      {this.maxDistance = Assignment.defaultMaxDistance});

  final AssignmentTarget target;

  /// [Assignment.maxDistance].
  final int maxDistance;

  /// Label isian yang berisi kode target ([Assignment.codeField]).
  final String codeField;

  /// Isian yang terisi dan terkunci di form.
  Map<String, dynamic> get lockedValues => codeField.isEmpty ? const {} : {codeField: target.code};
}
