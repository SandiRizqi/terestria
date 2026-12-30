import 'dart:async';
import 'dart:convert';

import '../../models/assignment.dart';
import '../../utils/app_logger.dart';
import '../api_service.dart';
import '../auth_service.dart';
import '../connectivity_service.dart';
import '../storage_service.dart';
import '../sync_service.dart';
import 'assignment_store.dart';

/// Hasil menyegarkan tugas, untuk pesan di layar.
enum AssignmentRefresh { done, notSupported, failed }

/// Menarik tugas dan target dari server. Tidak pernah melempar error: kegagalan di sini tidak
/// boleh menghentikan sync titik.
class AssignmentSync {
  AssignmentSync({
    ApiService? api,
    AssignmentStore? store,
    Future<String?> Function()? username,
    Future<bool> Function(String projectId)? hasProject,
    Future<void> Function(String projectId)? fetchProject,
    DateTime Function()? now,
    bool Function()? isOnline,
    this.timeout = const Duration(seconds: 20),
  })  : _api = api ?? ApiService(),
        store = store ?? AssignmentStore.instance,
        _username = username ?? _currentUsername,
        _hasProject = hasProject ??
            ((id) async => await StorageService().getProjectById(id) != null),
        _fetchProject = fetchProject ?? SyncService().refreshProjectFromServer,
        _now = now ?? DateTime.now,
        _isOnline = isOnline ?? (() => ConnectivityService().isOnline);

  static final AssignmentSync instance = AssignmentSync();

  static const endpoint = '/mobile/assignments/';

  /// Jarak minimal antar pengambilan otomatis (beranda dibuka).
  static const minRefresh = Duration(minutes: 2);

  static const _tag = 'ASSIGNMENT';

  final ApiService _api;
  final AssignmentStore store;
  final Future<String?> Function() _username;
  final Future<bool> Function(String projectId) _hasProject;
  final Future<void> Function(String projectId) _fetchProject;
  final DateTime Function() _now;
  final bool Function() _isOnline;

  /// Batas waktu pendek: endpoint yang lambat tidak menahan sync titik.
  final Duration timeout;

  Future<String?> currentUsername() => _username();

  static Future<String?> _currentUsername() async => (await AuthService().getUser())?.username;

  Future<void> _last = Future<void>.value();

  /// Percobaan otomatis terakhir, per user: ganti akun tidak menunggu jeda milik user lama.
  (String, DateTime)? _lastTry;

  /// Untuk beranda: paling sering sekali per [minRefresh], dan hanya saat online.
  Future<void> refreshIfDue() async {
    try {
      final username = await _username();
      if (username == null || !_isOnline()) return;
      final last = _lastTry;
      if (last != null && last.$1 == username && _now().difference(last.$2) < minRefresh) return;
      await refresh();
    } catch (e) {
      logWarn('Assignments could not be checked: $e', tag: _tag);
    }
  }

  /// Ambil daftar tugas, target yang berubah, dan project tugas yang belum ada di HP.
  Future<AssignmentRefresh> refresh() async {
    final missing = <String>{};
    final result = await _guardedRefresh(missing);
    // Di luar antrean: mengunduh project menunggu giliran sync, dan sync sendiri bisa sedang
    // menunggu antrean ini.
    for (final projectId in missing) {
      try {
        await _fetchProject(projectId);
      } catch (e) {
        logWarn('Project $projectId of an assignment could not be downloaded: $e', tag: _tag);
      }
    }
    if (missing.isNotEmpty) store.changes.value++;
    return result;
  }

  /// Satu putaran pada satu waktu. Project yang belum ada di HP dicatat di [missing].
  Future<AssignmentRefresh> _guardedRefresh(Set<String> missing) {
    final run = _last.then((_) async {
      try {
        return await _refresh(missing);
      } on ApiException catch (e) {
        logDebug('Assignment refresh stopped: ${e.message}', tag: _tag);
      } on TimeoutException {
        logDebug('Assignment refresh timed out', tag: _tag);
      } catch (e, st) {
        logError('Assignment refresh failed', tag: _tag, error: e, stack: st);
      }
      return AssignmentRefresh.failed;
    });
    _last = run;
    return run;
  }

  Future<AssignmentRefresh> _refresh(Set<String> missing) async {
    final username = await _username();
    if (username == null) return AssignmentRefresh.failed;
    _lastTry = (username, _now());
    final (status, body) = await _get(endpoint);
    // 404 pada daftar = server belum punya fitur ini. Tugas yang sudah di HP tidak dihapus.
    if (status == 404) return AssignmentRefresh.notSupported;
    final data = body?['data'];
    if (status != 200 || data is! List) return AssignmentRefresh.failed;

    final before = {for (final a in await store.list(username)) a.id: a};
    final server = <Map<String, dynamic>>[];
    for (final item in data) {
      try {
        final json = Map<String, dynamic>.from(item as Map);
        Assignment.fromJson(json);
        server.add(json);
      } catch (e) {
        logWarn('Skipping unreadable assignment: $e', tag: _tag);
      }
    }
    // Ganti akun selama menunggu server: jangan simpan milik user lama.
    if (await _username() != username) return AssignmentRefresh.failed;
    await store.saveList(username, server, _now());

    var ok = server.length == data.length;
    final versions = await store.targetVersions(username);
    // Dicatat lebih dulu: tanpa project-nya target tidak bisa direkam, walau unduhan target gagal.
    for (final json in server) {
      final projectId = Assignment.fromJson(json).projectId;
      if (!await _hasProject(projectId)) missing.add(projectId);
    }
    for (final json in server) {
      final a = Assignment.fromJson(json);
      if (!before.containsKey(a.id)) logInfo('New assignment ${a.id}', tag: _tag);
      if (!await _refreshTargets(username, a.id, versions[a.id])) ok = false;
    }
    return ok ? AssignmentRefresh.done : AssignmentRefresh.failed;
  }

  /// Satu tugas yang gagal tidak menghentikan tugas lain; koneksi putus menghentikan semuanya.
  Future<bool> _refreshTargets(String username, String id, String? version) async {
    final query = version == null ? '' : '?version=${Uri.encodeQueryComponent(version)}';
    final (status, body) = await _get('$endpoint$id/targets/$query');
    if (status != 200 || body == null) return false;
    if (body['unchanged'] == true) return true;
    final data = body['data'], fresh = body['version'];
    if (data is! List || fresh is! String) return false;
    try {
      await store.saveTargets(username, id, fresh,
          [for (final t in data) Map<String, dynamic>.from(t as Map)]);
      return true;
    } catch (e, st) {
      logError('Targets of $id could not be stored', tag: _tag, error: e, stack: st);
      return false;
    }
  }

  Future<(int, Map?)> _get(String path) async {
    final response = await _api.get(path).timeout(timeout);
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      // Halaman HTML (hotspot, gateway): bukan jawaban aplikasi.
    }
    return (response.statusCode, body is Map ? body : null);
  }
}
