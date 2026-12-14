import 'json_parse.dart';

/// Satu kejadian di riwayat titik dari server (tasks/spec-sync-record-history.md).
class RecordHistoryEntry {
  final DateTime? at;
  final String action;
  final String source;
  final String? actorName;
  final String? statusBefore;
  final String? statusAfter;
  final String? note;
  final Map<String, dynamic> changes;

  const RecordHistoryEntry({
    required this.at,
    required this.action,
    required this.source,
    this.actorName,
    this.statusBefore,
    this.statusAfter,
    this.note,
    this.changes = const {},
  });

  factory RecordHistoryEntry.fromJson(Map<String, dynamic> json) {
    final actor = json['actor'];
    final changes = json['changes'];
    final note = json['note'];
    return RecordHistoryEntry(
      at: parseDateTime(json['at']),
      action: (json['action'] ?? '').toString(),
      source: (json['source'] ?? '').toString(),
      actorName: actor is Map ? (actor['name'] ?? actor['username'])?.toString() : null,
      statusBefore: json['statusBefore']?.toString(),
      statusAfter: json['statusAfter']?.toString(),
      note: note == null || note.toString().isEmpty ? null : note.toString(),
      changes: changes is Map ? Map<String, dynamic>.from(changes) : const {},
    );
  }

  static const _verbs = {
    'created': 'Collected',
    'updated': 'Edited',
    'resubmitted': 'Sent again after fixing',
    'restored': 'Sent again after deletion',
    'deleted': 'Deleted',
    'verified': 'Verified',
    'rejected': 'Rejected',
  };

  /// Mis. "Rejected by Budi on the web".
  String get sentence {
    final verb = _verbs[action] ?? 'Changed';
    if (source == 'system') return '$verb automatically';
    final by = actorName == null ? '' : ' by $actorName';
    final where = source == 'app' ? ' in the app' : (source == 'web' ? ' on the web' : '');
    return '$verb$by$where';
  }

  /// Baris perubahan yang bisa dibaca: field (lama → baru), lokasi, foto, gaya.
  List<String> get changeLines {
    String show(Object? v) => v == null || v.toString().isEmpty ? '(empty)' : v.toString();
    final lines = <String>[];
    final fields = changes['fields'];
    if (fields is Map) {
      fields.forEach((label, pair) {
        if (pair is List && pair.length == 2) {
          lines.add('$label: ${show(pair[0])} → ${show(pair[1])}');
        }
      });
    }
    if (changes['points_moved'] == true) lines.add('Location moved');
    final photos = changes['photos'];
    if (photos is Map) {
      final added = parseInt(photos['added']) ?? 0, removed = parseInt(photos['removed']) ?? 0;
      if (added > 0) lines.add('$added photo${added == 1 ? '' : 's'} added');
      if (removed > 0) lines.add('$removed photo${removed == 1 ? '' : 's'} removed');
    }
    if (changes['style_changed'] == true) lines.add('Style changed');
    return lines;
  }
}
