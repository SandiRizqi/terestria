import 'package:geoform_app/models/form_field_model.dart';
import 'package:geoform_app/models/group_request.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/services/group_requests/group_request_store.dart';
import 'package:geoform_app/services/group_requests/group_request_sync.dart';
import 'package:http/http.dart' as http;

/// Penyimpanan project group di memori untuk test widget (SQLite sungguhan tidak jalan di dalam
/// `testWidgets`).
class MemoryGroupStore extends GroupRequestStore {
  final Map<String, GroupRequest> rows = {};
  OpenGroupList? list;

  @override
  Future<List<GroupRequest>> forProject(String username, String projectId) async =>
      rows.values.where((r) => r.username == username && r.projectId == projectId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  @override
  Future<GroupRequest?> byId(String id) async => rows[id];

  @override
  Future<void> save(GroupRequest request) async {
    rows[request.id] = request;
    changes.value++;
  }

  @override
  Future<void> delete(String id) async {
    rows.remove(id);
    changes.value++;
  }

  @override
  Future<OpenGroupList?> openGroups() async => list;
}

class _Offline implements ApiService {
  @override
  Future<http.Response> get(String endpoint,
          {Map<String, String>? headers, Map<String, dynamic>? queryParameters}) =>
      throw ApiException('offline', isConnectionError: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Layanan project group tanpa koneksi untuk user `budi`.
GroupRequestSync offlineGroupSync(MemoryGroupStore store) => GroupRequestSync(
    api: _Offline(),
    store: store,
    projectById: (_) async => null,
    username: () async => 'budi',
    isOnline: () => false);

FormFieldModel testField(String label, FieldType type,
        {bool required = false, List<String>? options}) =>
    FormFieldModel(id: label, label: label, type: type, required: required, options: options);

Project groupTestProject({List<FormFieldModel>? fields, String createdBy = 'budi'}) => Project(
      id: 'p1',
      name: 'Sensus Blok B07',
      description: 'Sensus pokok',
      geometryType: GeometryType.point,
      formFields: fields ?? [testField('Blok', FieldType.text)],
      createdAt: DateTime.utc(2026, 12, 1),
      updatedAt: DateTime.utc(2026, 12, 1),
      isSynced: true,
      createdBy: createdBy,
    );

OpenGroup testGroup(int id, String name,
        {String description = '', List<Map<String, Object?>>? fields}) =>
    OpenGroup(
        id: id,
        name: name,
        description: description,
        geometryType: 'point',
        formFields: fields ??
            const [
              {'label': 'Blok', 'type': 'text'}
            ]);

GroupRequest testRequest(
  String id, {
  int groupId = 1,
  String groupName = 'Sensus Pokok 2026',
  String? status,
  GroupRequestLocal? local,
  String decisionNote = '',
  String? errorCode,
  String? errorMessage,
  bool inGroup = false,
  int day = 1,
}) =>
    GroupRequest(
      id: id,
      projectId: 'p1',
      groupId: groupId,
      groupName: groupName,
      username: 'budi',
      createdAt: DateTime.utc(2026, 12, day),
      status: status,
      local: local,
      decisionNote: decisionNote,
      errorCode: errorCode,
      errorMessage: errorMessage,
      inGroup: inGroup,
    );
