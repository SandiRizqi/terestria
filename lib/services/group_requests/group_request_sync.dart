import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../../models/group_request.dart';
import '../../models/project_model.dart';
import '../../utils/app_logger.dart';
import '../api_service.dart';
import '../auth_service.dart';
import '../connectivity_service.dart';
import '../storage_service.dart';
import 'group_request_store.dart';

/// Menghentikan putaran ini tanpa dianggap gagal: tidak ada koneksi, login habis, atau server
/// sedang bermasalah. Antrean dicoba lagi pada sync berikutnya.
class _StopRun implements Exception {}

/// Mengirim antrean permintaan project group dan menarik statusnya. Server menentukan status, dan
/// setiap kirim boleh diulang (`id` dibuat di HP). Tidak pernah melempar error: kegagalan di sini
/// tidak boleh menghentikan sync titik.
class GroupRequestSync {
  GroupRequestSync({
    ApiService? api,
    GroupRequestStore? store,
    Future<Project?> Function(String id)? projectById,
    Future<String?> Function()? username,
    DateTime Function()? now,
    bool Function()? isOnline,
    this.timeout = const Duration(seconds: 15),
  })  : _api = api ?? ApiService(),
        store = store ?? GroupRequestStore.instance,
        _projectById = projectById ?? StorageService().getProjectById,
        _username = username ?? _currentUsername,
        _now = now ?? DateTime.now,
        _isOnline = isOnline ?? (() => ConnectivityService().isOnline);

  static final GroupRequestSync instance = GroupRequestSync();

  static const requestsEndpoint = '/mobile/group-requests/';
  static const openGroupsEndpoint = '/mobile/projectgroups/open/';

  /// Batas waktu pendek: endpoint yang lambat tidak menahan pengiriman titik.
  final Duration timeout;

  /// Jarak minimal antar pengambilan status saat detail project dibuka.
  static const minRefresh = Duration(minutes: 1);

  /// Daftar group yang lebih tua dari ini disegarkan saat sync.
  static const groupsMaxAge = Duration(hours: 1);

  /// Jarak minimal antar percobaan mengambil daftar group secara otomatis.
  static const groupsRetry = Duration(minutes: 10);

  /// Jumlah permintaan terbaru yang dikirim server.
  static const serverListLimit = 200;

  static const _tag = 'GROUP_REQ';

  final ApiService _api;
  final GroupRequestStore store;
  final Future<Project?> Function(String id) _projectById;
  final Future<String?> Function() _username;
  final DateTime Function() _now;
  final bool Function() _isOnline;

  Future<String?> currentUsername() => _username();

  static Future<String?> _currentUsername() async => (await AuthService().getUser())?.username;

  Future<void> _last = Future<void>.value();
  DateTime? _lastGroupsTry;
  DateTime? _lastRefresh;

  /// Satu putaran pada satu waktu, supaya daftar status lama tidak menimpa kiriman yang baru.
  Future<void> _guard(String what, Future<void> Function() body) {
    final run = _last.then((_) async {
      try {
        await body();
      } on _StopRun {
        logDebug('$what stopped: server not available', tag: _tag);
      } catch (e, st) {
        logError('$what failed', tag: _tag, error: e, stack: st);
      }
    });
    _last = run;
    return run;
  }

  /// Bagian dari sync: segarkan daftar group yang sudah tua, kirim antrean, tarik status.
  Future<void> run() => _guard('Group request sync', () async {
        final username = await _username();
        if (username == null) return;
        final groups = await store.openGroups();
        var supported = groups != null;
        if (_dueForGroups(groups)) supported = await _refreshGroups();
        final queue = await store.queued(username);
        // Server lama tanpa antrean: tidak ada yang perlu ditanyakan.
        if (!supported && queue.isEmpty) return;
        for (final request in queue) {
          await (request.local == GroupRequestLocal.cancelQueued
              ? _sendCancel(request)
              : _send(request));
        }
        await _pull(username);
      });

  /// Tarik status saja (detail project dibuka, notifikasi tiba).
  Future<void> refreshMine({bool force = false}) {
    final last = _lastRefresh;
    if (!force &&
        (!_isOnline() || last != null && _now().difference(last) < minRefresh)) {
      return Future.value();
    }
    _lastRefresh = _now();
    return _guard('Group request refresh', () async {
      final username = await _username();
      if (username != null) await _pull(username);
    });
  }

  /// Segarkan daftar group. [force] = user membuka layar pilih group.
  Future<void> refreshGroups({bool force = false}) => _guard('Group list refresh', () async {
        if (await _username() == null) return;
        if (force || _isOnline() && _dueForGroups(await store.openGroups())) {
          await _refreshGroups();
        }
      });

  /// Antrekan permintaan baru; null bila tidak ada user yang login.
  Future<GroupRequest?> queue(Project project, OpenGroup group, {String note = ''}) async {
    final username = await _username();
    if (username == null) return null;
    final request = GroupRequest(
      id: const Uuid().v4(),
      projectId: project.id,
      groupId: group.id,
      groupName: group.name,
      username: username,
      createdAt: _now(),
      note: note.trim(),
      local: GroupRequestLocal.queued,
    );
    await store.save(request);
    return request;
  }

  /// Batalkan. Yang belum pernah dikirim cukup dihapus dari HP.
  Future<void> cancel(GroupRequest request) async {
    final current = await store.byId(request.id);
    if (current == null || !current.canCancel) return;
    if (current.sendAttempted) {
      await store.save(current.copyWith(local: GroupRequestLocal.cancelQueued));
    } else {
      await store.delete(current.id);
    }
  }

  bool _dueForGroups(OpenGroupList? groups) {
    final tried = _lastGroupsTry;
    if (tried != null && _now().difference(tried) < groupsRetry) return false;
    return groups == null || _now().difference(groups.fetchedAt) > groupsMaxAge;
  }

  /// False bila server belum mendukung fitur ini.
  Future<bool> _refreshGroups() async {
    _lastGroupsTry = _now();
    final response = await _call(() => _api.get(openGroupsEndpoint));
    if (response.status == 404) {
      await store.clearOpenGroups();
      return false;
    }
    final data = response.body?['data'];
    if (response.status != 200 || data is! List) throw _StopRun();
    await store.saveOpenGroups(OpenGroupList(OpenGroup.listFromJson(data), _now()));
    return true;
  }

  Future<void> _send(GroupRequest request) async {
    final project = await _projectById(request.projectId);
    if (project == null) return store.delete(request.id);
    // Server menilai form yang tersimpan di sana, jadi form terbaru harus sampai dulu.
    if (!project.isSynced) return;
    // Dibatalkan user sesudah antrean dibaca.
    if ((await store.byId(request.id))?.local != GroupRequestLocal.queued) return;

    await store.save(request.copyWith(sendAttempted: true));
    final response = await _call(() => _api.post(requestsEndpoint,
        body: {
          'id': request.id,
          'projectId': request.projectId,
          'groupId': request.groupId,
          'note': request.note,
        },
        timeout: timeout));
    if (response.status == 200 || response.status == 201) {
      return _adopt(request, response.body?['data']);
    }
    final code = response.errorCode;
    // Tanpa kode = bukan jawaban aplikasi (server lama, gateway): coba lagi nanti.
    if (code == null || code == 'project_not_on_server') return;
    logInfo('Group request ${request.id} not accepted: $code', tag: _tag);
    if (await store.byId(request.id) != null) {
      await store.save(request.copyWith(
        local: GroupRequestLocal.failed,
        sendAttempted: true,
        errorCode: code,
        errorMessage: response.message,
        errorIssues: GroupRequest.issuesFromJson(response.body?['errors']),
      ));
    }
    if (code == 'group_closed' || code == 'incompatible') await _refreshGroups();
  }

  Future<void> _sendCancel(GroupRequest request) async {
    final response =
        await _call(() => _api.post('$requestsEndpoint${request.id}/cancel/', timeout: timeout));
    if (response.status == 200 || response.errorCode == 'already_decided') {
      return _adopt(request, response.body?['data']);
    }
    // Kiriman sebelumnya memang tidak pernah sampai.
    if (response.errorCode == 'not_found') await store.delete(request.id);
  }

  /// Simpan versi server. `id`-nya bisa berbeda bila project ini sudah menunggu di group yang
  /// sama (diajukan dari HP lain).
  Future<void> _adopt(GroupRequest sent, Object? json) async {
    final server = GroupRequest.fromServer(json, sent.username);
    if (server == null) throw _StopRun();
    // Dibatalkan user selagi dikirim: pembatalannya tetap berlaku.
    final cancelled = sent.local == GroupRequestLocal.queued &&
        server.status == 'pending' &&
        (await store.byId(sent.id))?.local == GroupRequestLocal.cancelQueued;
    if (server.id != sent.id) await store.delete(sent.id);
    await store
        .save(cancelled ? server.copyWith(local: GroupRequestLocal.cancelQueued) : server);
  }

  Future<void> _pull(String username) async {
    final response = await _call(() => _api.get(requestsEndpoint));
    final data = response.body?['data'];
    if (response.status != 200 || data is! List) return;
    final rows =
        data.map((j) => GroupRequest.fromServer(j, username)).whereType<GroupRequest>().toList();
    // Baris yang tidak terbaca berarti daftar tidak lengkap: jangan hapus apa pun.
    await store.applyServer(username, rows,
        complete: data.length < serverListLimit && rows.length == data.length);
    _lastRefresh = _now();
  }

  Future<_Reply> _call(Future<http.Response> Function() send) async {
    final http.Response response;
    try {
      response = await send().timeout(timeout);
    } on ApiException {
      throw _StopRun();
    } on TimeoutException {
      throw _StopRun();
    }
    if (response.statusCode == 401 || response.statusCode >= 500) throw _StopRun();
    Object? body;
    try {
      body = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      // Halaman HTML (hotspot, gateway): bukan jawaban aplikasi.
    }
    return _Reply(response.statusCode, body is Map ? body : null);
  }
}

class _Reply {
  const _Reply(this.status, this.body);

  final int status;
  final Map? body;

  String? get errorCode => body?['error_code']?.toString();
  String? get message => body?['message']?.toString();
}
