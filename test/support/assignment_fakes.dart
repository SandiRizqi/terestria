import 'package:geoform_app/models/assignment.dart';
import 'package:geoform_app/services/assignments/assignment_source.dart';

/// Isi tugas di memori untuk test widget (SQLite sungguhan tidak jalan di `testWidgets`).
class FakeAssignmentSource extends AssignmentSource {
  FakeAssignmentSource(this.views, {this.fetched});

  List<AssignmentView> views;
  DateTime? fetched;

  @override
  Future<DateTime?> fetchedAt() async => fetched;

  @override
  Future<List<AssignmentView>> list() async => views;

  @override
  Future<AssignmentView?> byId(String id) async =>
      views.where((v) => v.assignment.id == id).firstOrNull;
}

Assignment testAssignment(String id,
        {String? name,
        AssignmentStatus status = AssignmentStatus.active,
        String? startsOn,
        String? dueOn,
        bool autoClose = false,
        String instructions = ''}) =>
    Assignment(
        id: id,
        name: name ?? 'Tugas $id',
        projectId: 'p1',
        status: status,
        startsOn: startsOn,
        dueOn: dueOn,
        autoClose: autoClose,
        instructions: instructions,
        companyName: 'PT Contoh Agri',
        contextLabel: 'Semester 1 2027',
        codeField: 'Plot ID');

AssignmentTarget testTarget(String code,
        {TargetStatus status = TargetStatus.todo,
        String? doneBy,
        String? assigneeName,
        bool cancelled = false,
        double? latitude,
        double? longitude,
        Map<String, dynamic> info = const {}}) =>
    AssignmentTarget(
        id: 'id-$code',
        code: code,
        status: status,
        doneBy: doneBy,
        assigneeName: assigneeName,
        cancelled: cancelled,
        latitude: latitude,
        longitude: longitude,
        info: info);
