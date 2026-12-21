import 'dart:convert';

import '../services/group_requests/group_compat.dart';
import 'json_parse.dart';
import 'project_model.dart';

/// Project group yang menerima permintaan (`GET /mobile/projectgroups/open/`).
class OpenGroup {
  const OpenGroup({
    required this.id,
    required this.name,
    required this.description,
    required this.geometryType,
    required this.formFields,
  });

  final int id;
  final String name;
  final String description;
  final String geometryType;

  /// Format mentah dari server: tipe yang belum dikenal app ini tetap dibandingkan apa adanya.
  final List<dynamic> formFields;

  static OpenGroup? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = parseInt(json['id']);
    if (id == null) return null;
    return OpenGroup(
      id: id,
      name: parseString(json['name']) ?? '',
      description: parseString(json['description']) ?? '',
      geometryType: parseString(json['geometryType']) ?? '',
      formFields: json['formFields'] is List ? json['formFields'] as List : const [],
    );
  }

  static List<OpenGroup> listFromJson(Object? json) =>
      json is List ? json.map(OpenGroup.fromJson).whereType<OpenGroup>().toList() : const [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'description': description,
        'geometryType': geometryType,
        'formFields': formFields,
      };

  GroupCompat check(Project project) => checkGroupCompat(
        template: formFields,
        groupGeometry: geometryType,
        projectGeometry: project.geometryType.name,
        formFields: [for (final f in project.formFields) f.toSyncJson()],
      );
}

/// Salinan daftar group di HP beserta waktu pengambilannya.
class OpenGroupList {
  const OpenGroupList(this.groups, this.fetchedAt);

  final List<OpenGroup> groups;
  final DateTime fetchedAt;
}

/// Keadaan di HP yang belum sampai ke server, atau yang ditolak server.
enum GroupRequestLocal { queued, cancelQueued, failed }

/// Keadaan yang ditampilkan ke user.
enum GroupRequestState {
  waitingToSend,
  notSent,
  cancelling,
  waitingForApproval,
  approved,
  removedFromGroup,
  rejected,
  cancelled,
}

/// Permintaan memasukkan project ke project group. Server menentukan [status]; HP menyimpan
/// antrean ([local]) dan salinan terakhir.
class GroupRequest {
  const GroupRequest({
    required this.id,
    required this.projectId,
    required this.groupId,
    required this.groupName,
    required this.username,
    required this.createdAt,
    this.note = '',
    this.status,
    this.local,
    this.sendAttempted = false,
    this.errorCode,
    this.errorMessage,
    this.errorIssues = const [],
    this.decidedAt,
    this.decisionNote = '',
    this.inGroup = false,
  });

  final String id;
  final String projectId;

  /// Null bila group sudah dihapus di server.
  final int? groupId;
  final String groupName;
  final String username;
  final DateTime createdAt;
  final String note;

  /// `pending`, `approved`, `rejected`, `cancelled`; null = belum pernah diterima server.
  final String? status;
  final GroupRequestLocal? local;

  /// Pernah dikirim: respons bisa hilang padahal server menerimanya.
  final bool sendAttempted;
  final String? errorCode;
  final String? errorMessage;
  final List<CompatIssue> errorIssues;
  final DateTime? decidedAt;
  final String decisionNote;
  final bool inGroup;

  GroupRequestState get state => switch (local) {
        GroupRequestLocal.queued => GroupRequestState.waitingToSend,
        GroupRequestLocal.cancelQueued => GroupRequestState.cancelling,
        GroupRequestLocal.failed => GroupRequestState.notSent,
        null => switch (status) {
            'approved' =>
              inGroup ? GroupRequestState.approved : GroupRequestState.removedFromGroup,
            'rejected' => GroupRequestState.rejected,
            'cancelled' => GroupRequestState.cancelled,
            _ => GroupRequestState.waitingForApproval,
          },
      };

  /// Masih berjalan atau sudah masuk: tidak perlu diajukan lagi ke group yang sama.
  bool get isActive => switch (state) {
        GroupRequestState.waitingToSend ||
        GroupRequestState.cancelling ||
        GroupRequestState.waitingForApproval ||
        GroupRequestState.approved =>
          true,
        GroupRequestState.notSent => errorCode == 'already_in_group',
        _ => false,
      };

  bool get canCancel =>
      state == GroupRequestState.waitingToSend || state == GroupRequestState.waitingForApproval;

  GroupRequest copyWith({
    GroupRequestLocal? local,
    bool? sendAttempted,
    String? errorCode,
    String? errorMessage,
    List<CompatIssue>? errorIssues,
  }) =>
      GroupRequest(
        id: id,
        projectId: projectId,
        groupId: groupId,
        groupName: groupName,
        username: username,
        createdAt: createdAt,
        note: note,
        status: status,
        local: local ?? this.local,
        sendAttempted: sendAttempted ?? this.sendAttempted,
        errorCode: errorCode ?? this.errorCode,
        errorMessage: errorMessage ?? this.errorMessage,
        errorIssues: errorIssues ?? this.errorIssues,
        decidedAt: decidedAt,
        decisionNote: decisionNote,
        inGroup: inGroup,
      );

  /// Permintaan dari server; null bila bentuknya tidak dikenal.
  static GroupRequest? fromServer(Object? json, String username) {
    if (json is! Map) return null;
    final id = parseString(json['id']);
    final projectId = parseString(json['projectId']);
    final status = parseString(json['status']);
    if (id == null || projectId == null || status == null) return null;
    return GroupRequest(
      id: id,
      projectId: projectId,
      groupId: parseInt(json['groupId']),
      groupName: parseString(json['groupName']) ?? '',
      username: username,
      createdAt: DateTime.tryParse('${json['requestedAt']}')?.toLocal() ?? DateTime.now(),
      note: parseString(json['note']) ?? '',
      status: status,
      sendAttempted: true,
      decidedAt: DateTime.tryParse('${json['decidedAt']}')?.toLocal(),
      decisionNote: parseString(json['decisionNote']) ?? '',
      inGroup: parseBool(json['inGroup']),
    );
  }

  Map<String, Object?> toRow() => {
        'id': id,
        'projectId': projectId,
        'groupId': groupId,
        'groupName': groupName,
        'username': username,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'note': note,
        'status': status,
        'localState': local?.name,
        'sendAttempted': sendAttempted ? 1 : 0,
        'errorCode': errorCode,
        'errorMessage': errorMessage,
        'errorIssues': jsonEncode([for (final i in errorIssues) i.toJson()]),
        'decidedAt': decidedAt?.millisecondsSinceEpoch,
        'decisionNote': decisionNote,
        'inGroup': inGroup ? 1 : 0,
      };

  static GroupRequest fromRow(Map<String, Object?> row) {
    final decidedAt = row['decidedAt'] as int?;
    return GroupRequest(
      id: row['id'] as String,
      projectId: row['projectId'] as String,
      groupId: row['groupId'] as int?,
      groupName: row['groupName'] as String,
      username: row['username'] as String,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['createdAt'] as int),
      note: row['note'] as String? ?? '',
      status: row['status'] as String?,
      local: GroupRequestLocal.values.asNameMap()[row['localState']],
      sendAttempted: row['sendAttempted'] == 1,
      errorCode: row['errorCode'] as String?,
      errorMessage: row['errorMessage'] as String?,
      errorIssues: issuesFromJson(_tryDecode(row['errorIssues'])),
      decidedAt: decidedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(decidedAt),
      decisionNote: row['decisionNote'] as String? ?? '',
      inGroup: row['inGroup'] == 1,
    );
  }

  static List<CompatIssue> issuesFromJson(Object? json) =>
      json is List ? json.map(CompatIssue.fromJson).whereType<CompatIssue>().toList() : const [];

  static Object? _tryDecode(Object? text) {
    try {
      return text is String ? jsonDecode(text) : null;
    } catch (_) {
      return null;
    }
  }
}
