import '../../models/assignment.dart';
import '../../models/geo_data_model.dart';
import '../auth_service.dart';
import '../database_service.dart';
import 'assignment_rules.dart';
import 'assignment_store.dart';

/// Satu tugas seperti yang tampil di HP: status target sudah memperhitungkan titik di HP ini.
class AssignmentView {
  AssignmentView(this.assignment, this.targets, {this.myRecords = const {}, this.username});

  /// [records] adalah titik di project tugas ini, terbaru dulu.
  factory AssignmentView.build(Assignment assignment, List<AssignmentTarget> targets,
      List<GeoData> records, String? username) {
    final byCode = {for (final t in targets) t.code: t.id};
    final mine = <String, String>{};
    for (final r in records) {
      if (!sameUser(r.collectedBy, username) || r.deletedOnServer) continue;
      final id = r.targetId ?? byCode[r.formData[assignment.codeField]];
      if (id != null) mine.putIfAbsent(id, () => r.id);
    }
    return AssignmentView(
        assignment,
        [
          for (final t in withLocalRecords(assignment, targets, records, username))
            // Target yang dibatalkan hanya ditampilkan bila sudah dikerjakan di HP ini.
            if (!t.cancelled || mine.containsKey(t.id)) t,
        ],
        myRecords: mine,
        username: username);
  }

  final Assignment assignment;
  final List<AssignmentTarget> targets;

  /// Titik terakhir milik user ini per target: `{id target: id titik}`.
  final Map<String, String> myRecords;
  final String? username;

  ({int done, int total}) get progress =>
      targets.isEmpty ? progressOfCounts(assignment.counts) : progressOf(targets);
}

/// Pembaca tugas milik akun yang login, seluruhnya dari HP.
class AssignmentSource {
  const AssignmentSource();

  static Future<String?> _user() async => (await AuthService().getUser())?.username;

  /// Kapan daftar terakhir diambil; null = server belum mendukung, menu disembunyikan.
  Future<DateTime?> fetchedAt() async {
    final user = await _user();
    return user == null ? null : AssignmentStore.instance.fetchedAt(user);
  }

  Future<List<AssignmentView>> list() async {
    final user = await _user();
    if (user == null) return const [];
    return [for (final a in await AssignmentStore.instance.list(user)) await _view(a, user)];
  }

  Future<AssignmentView?> byId(String id) async {
    final user = await _user();
    final a = user == null ? null : await AssignmentStore.instance.byId(user, id);
    return a == null ? null : _view(a, user!);
  }

  Future<Assignment?> byProject(String projectId) async {
    final user = await _user();
    return user == null ? null : AssignmentStore.instance.byProject(user, projectId);
  }

  /// Project milik tugas; tampil di Assignments, bukan di daftar Projects.
  Future<Set<String>> projectIds() async {
    final user = await _user();
    if (user == null) return const {};
    return {for (final a in await AssignmentStore.instance.list(user)) a.projectId};
  }

  Future<AssignmentView> _view(Assignment a, String user) async => AssignmentView.build(
      a,
      await AssignmentStore.instance.targets(user, a.id),
      (await DatabaseService().loadGeoDataListChecked(a.projectId)).records,
      user);
}
