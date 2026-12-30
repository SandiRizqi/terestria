import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../screens/assignments/assignment_detail_screen.dart';
import '../screens/fixes/needs_fixing_screen.dart';
import '../screens/project/project_detail_screen.dart';
import '../utils/app_logger.dart';
import 'assignments/assignment_sync.dart';
import 'auth_service.dart';
import 'group_requests/group_request_sync.dart';
import 'storage_service.dart';
import 'sync_service.dart';

/// Notifikasi tentang titik (tasks/spec-sync-notify-refresh.md): unduh titiknya saat
/// notifikasi tiba di foreground atau dibuka, lalu buka titik itu saat di-tap.
/// Notifikasi keputusan project group: segarkan statusnya, lalu buka project-nya saat di-tap.
/// Notifikasi tugas: segarkan daftar tugas, lalu buka tugasnya saat di-tap.
class PushDispatcher {
  PushDispatcher({
    Future<RecordRefresh> Function(String id)? refresh,
    Future<void> Function(String? projectId, String id)? openRecord,
    Future<void> Function(String? message)? openNeedsFixing,
    Future<bool> Function(String id)? recordExists,
    bool Function()? canNavigate,
    Future<bool> Function()? isLoggedIn,
    Future<void> Function()? refreshGroupRequests,
    Future<void> Function(String projectId)? openProject,
    Future<void> Function()? refreshAssignments,
    Future<void> Function(String assignmentId)? openAssignment,
  })  : _refresh = refresh ?? SyncService().refreshRecordFromServer,
        _canNavigate = canNavigate,
        _isLoggedIn = isLoggedIn ?? (() async => await AuthService().getUser() != null),
        _refreshGroupRequests = refreshGroupRequests ??
            (() => GroupRequestSync.instance.refreshMine(force: true)),
        _openProject = openProject,
        _refreshAssignments = refreshAssignments ?? AssignmentSync.instance.refresh,
        _openAssignment = openAssignment,
        _openRecord = openRecord,
        _openNeedsFixing = openNeedsFixing,
        _recordExists =
            recordExists ?? ((id) async => await StorageService().getGeoDataById(id) != null);

  static final PushDispatcher instance = PushDispatcher();

  /// Navigator app (diisi main.dart) untuk membuka layar dari notifikasi.
  GlobalKey<NavigatorState>? navigatorKey;

  final Future<RecordRefresh> Function(String id) _refresh;
  final Future<void> Function(String? projectId, String id)? _openRecord;
  final Future<void> Function(String? message)? _openNeedsFixing;
  final Future<bool> Function(String id) _recordExists;
  final Future<void> Function() _refreshGroupRequests;
  final Future<void> Function(String projectId)? _openProject;
  final Future<void> Function() _refreshAssignments;
  final Future<void> Function(String assignmentId)? _openAssignment;
  final bool Function()? _canNavigate;
  final Future<bool> Function() _isLoggedIn;

  /// Notifikasi yang di-tap sebelum layar siap (app dibuka dari keadaan mati).
  Map? _pending;

  bool get _navigatorReady =>
      _canNavigate?.call() ?? (_openRecord != null || navigatorKey?.currentState != null);

  static const knownTypes = {'record_rejected'};

  /// Id titik dari [data] notifikasi berjenis dikenal; null bila bukan.
  static String? recordId(Map data) {
    if (!knownTypes.contains(data['type'])) return null;
    final id = data['geodata_id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  /// Id project dari notifikasi keputusan project group; null bila jenis lain. Status di dalam
  /// notifikasi tidak dipakai: yang ditampilkan selalu dari server.
  static String? groupProjectId(Map data) {
    if (data['type'] != 'group_request_decided') return null;
    final id = data['project_id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  /// Id tugas dari notifikasi perubahan tugas; null bila jenis lain.
  static String? assignmentId(Map data) {
    if (data['type'] != 'assignment_changed') return null;
    final id = data['assignment_id'];
    return id is String && id.isNotEmpty ? id : null;
  }

  static String encodePayload(Map<String, dynamic> data) => jsonEncode(data);

  /// Payload notifikasi lokal → data; null bila bukan JSON (notifikasi versi lama).
  static Map<String, dynamic>? decodePayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final v = jsonDecode(payload);
      return v is Map ? Map<String, dynamic>.from(v) : null;
    } catch (_) {
      return null;
    }
  }

  /// Notifikasi tiba saat app terbuka: unduh titiknya (offline → auto-sync berikutnya).
  Future<void> onForeground(Map data) async {
    if (groupProjectId(data) != null) return _refreshGroupRequests();
    if (assignmentId(data) != null) return _refreshAssignments();
    final id = recordId(data);
    if (id == null) return;
    // Titik yang ditolak bisa milik tugas: targetnya kembali perlu dikerjakan.
    unawaited(_refreshAssignments());
    final outcome = await _refresh(id);
    logInfo('Notification for $id: $outcome', tag: 'PUSH');
  }

  /// Notifikasi di-tap (atau dibuka dari inbox): buka titiknya. Titik yang sudah ada di HP
  /// dibuka langsung dan diperbarui di belakang (tidak menunggu sync yang sedang berjalan);
  /// titik yang belum ada diunduh dulu. Sebelum layar siap, dibuka lewat [flushPending].
  Future<void> onOpened(Map data) async {
    final groupProject = groupProjectId(data);
    if (groupProject != null) {
      unawaited(_refreshGroupRequests());
      if (_navigatorReady) return (_openProject ?? _defaultOpenProject)(groupProject);
      _pending = Map.of(data);
      return;
    }
    final assignment = assignmentId(data);
    if (assignment != null) {
      if (_navigatorReady) return (_openAssignment ?? _defaultOpenAssignment)(assignment);
      _pending = Map.of(data);
      return;
    }
    final id = recordId(data);
    if (id == null) return;
    unawaited(_refreshAssignments());
    final projectId = data['project_id']?.toString();
    if (!_navigatorReady) {
      _pending = Map.of(data);
      unawaited(_refresh(id));
      return;
    }
    if (await _recordExists(id)) {
      await (_openRecord ?? _defaultOpenRecord)(projectId, id);
      unawaited(_refresh(id));
      return;
    }
    final outcome = await _refresh(id);
    logInfo('Opened notification for $id: $outcome', tag: 'PUSH');
    if (outcome != RecordRefresh.deleted && await _recordExists(id)) {
      await (_openRecord ?? _defaultOpenRecord)(projectId, id);
    } else {
      await (_openNeedsFixing ?? _defaultOpenNeedsFixing)(
          outcome == RecordRefresh.offline
              ? 'Connect to the internet to open this point.'
              : 'This point is no longer available.');
    }
  }

  /// Buka notifikasi yang tertunda bila layar sudah siap dan user sudah login (dipanggil
  /// sesudah frame pertama dan saat beranda terbuka).
  Future<void> flushPending() async {
    final data = _pending;
    if (data == null || !_navigatorReady || !await _isLoggedIn()) return;
    if (!identical(_pending, data)) return;
    _pending = null;
    final groupProject = groupProjectId(data);
    if (groupProject != null) return (_openProject ?? _defaultOpenProject)(groupProject);
    final assignment = assignmentId(data);
    if (assignment != null) return (_openAssignment ?? _defaultOpenAssignment)(assignment);
    final id = recordId(data);
    if (id == null) return;
    final projectId = data['project_id']?.toString();
    // Unduhan saat notifikasi dibuka mungkin belum selesai: coba sekali lagi.
    if (await _recordExists(id) ||
        (await _refresh(id) != RecordRefresh.deleted && await _recordExists(id))) {
      await (_openRecord ?? _defaultOpenRecord)(projectId, id);
    } else {
      await (_openNeedsFixing ?? _defaultOpenNeedsFixing)('This point is no longer available.');
    }
  }

  Future<void> _defaultOpenRecord(String? projectId, String id) async {
    final nav = navigatorKey?.currentState;
    if (nav == null) return;
    final record = await StorageService().getGeoDataById(id);
    final project = await StorageService().getProjectById(projectId ?? record?.projectId ?? '');
    if (project == null) return _defaultOpenNeedsFixing(null);
    await nav.push(MaterialPageRoute(
        builder: (_) => ProjectDetailScreen(project: project, openRecordId: id)));
  }

  Future<void> _defaultOpenProject(String projectId) async {
    final project = await StorageService().getProjectById(projectId) ??
        await SyncService().refreshProjectFromServer(projectId);
    final nav = navigatorKey?.currentState;
    if (nav == null || !nav.mounted) return;
    if (project == null) {
      ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(const SnackBar(
          content: Text('This project is not on this phone. Connect to the internet and try again.')));
      return;
    }
    await nav.push(MaterialPageRoute(builder: (_) => ProjectDetailScreen(project: project)));
  }

  /// Layar tugas menyegarkan diri saat dibuka, dan menjelaskan bila tugasnya sudah tidak ada.
  Future<void> _defaultOpenAssignment(String assignmentId) async {
    await navigatorKey?.currentState?.push(MaterialPageRoute(
        builder: (_) => AssignmentDetailScreen(assignmentId: assignmentId)));
  }

  Future<void> _defaultOpenNeedsFixing(String? message) async {
    final nav = navigatorKey?.currentState;
    if (nav == null) return;
    if (message != null) {
      ScaffoldMessenger.maybeOf(nav.context)?.showSnackBar(SnackBar(content: Text(message)));
    }
    await nav.push(MaterialPageRoute(builder: (_) => const NeedsFixingScreen()));
  }
}
