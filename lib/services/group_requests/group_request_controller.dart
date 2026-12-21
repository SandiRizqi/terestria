import 'package:flutter/foundation.dart';

import '../../models/group_request.dart';
import '../../models/project_model.dart';
import '../../utils/app_logger.dart';
import '../../utils/project_permissions.dart';
import 'group_request_store.dart';
import 'group_request_sync.dart';

/// Permintaan terbaru untuk setiap group; yang terbarunya sudah dibatalkan tidak ditampilkan.
/// [requests] berurutan dari yang terbaru.
List<GroupRequest> latestPerGroup(List<GroupRequest> requests) {
  final seen = <Object>{};
  return [
    for (final r in requests)
      if (seen.add(r.groupId ?? r.id) && r.state != GroupRequestState.cancelled) r,
  ];
}

/// Keadaan project group untuk satu project: dipakai detail project dan layar pilih group.
/// Kegagalan membaca tidak pernah mengganggu layar pemakainya; fiturnya hanya tidak tampil.
class GroupRequestController extends ChangeNotifier {
  GroupRequestController(this.projectId, {GroupRequestSync? sync})
      : sync = sync ?? GroupRequestSync.instance {
    store.changes.addListener(reload);
  }

  final String projectId;
  final GroupRequestSync sync;
  GroupRequestStore get store => sync.store;

  /// Null: daftar belum pernah diambil, atau server belum mendukung fitur ini.
  OpenGroupList? groups;
  List<GroupRequest> requests = const [];
  bool _disposed = false;

  bool get supported => groups != null;

  GroupRequest? activeFor(int groupId) =>
      requests.where((r) => r.groupId == groupId && r.isActive).firstOrNull;

  /// Muat salinan di HP, lalu segarkan dari server. Hanya untuk pembuat project.
  Future<void> start(Project project) async {
    try {
      if (!isProjectCreator(project, await sync.currentUsername())) return;
      await reload();
      await sync.refreshGroups();
      if (supported) await sync.refreshMine();
    } catch (e) {
      logWarn('Project groups not available: $e', tag: 'GROUP_REQ');
    }
  }

  Future<void> reload() async {
    try {
      final username = await sync.currentUsername();
      if (username == null || _disposed) return;
      final list = await store.openGroups();
      final mine = latestPerGroup(await store.forProject(username, projectId));
      if (_disposed) return;
      groups = list;
      requests = mine;
      notifyListeners();
    } catch (e) {
      logWarn('Project groups could not be read: $e', tag: 'GROUP_REQ');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    store.changes.removeListener(reload);
    super.dispose();
  }
}
