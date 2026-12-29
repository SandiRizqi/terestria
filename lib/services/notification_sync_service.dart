import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/notification_model.dart';
import 'api_service.dart';
import 'database_service.dart';
import 'notification_event_service.dart';

import '../utils/app_logger.dart';
/// Id lokal yang STABIL untuk sebuah notifikasi berdasarkan `data` FCM/server.
///
/// Push (FCM) dan hasil sync inbox server harus menghasilkan id yang sama agar
/// tidak dobel (tabel `notifications` PRIMARY KEY = id, upsert replace). Skema:
/// `"<type|notif>_<object_id>"`. Null bila tak ada `object_id`.
String? stableNotificationId(Map<String, dynamic>? data) {
  if (data == null) return null;
  final objectId = data['object_id'];
  if (objectId == null || '$objectId'.isEmpty) return null;
  final type = (data['type'] ?? 'notif').toString();
  return '${type}_$objectId';
}

/// Petakan satu item inbox server → [NotificationModel] dengan id stabil.
NotificationModel notificationFromServerItem(Map<String, dynamic> item) {
  final type = (item['model_name'] ?? 'notif').toString();
  final objectId = '${item['object_id'] ?? ''}';
  final data = <String, dynamic>{
    'type': type,
    'object_id': objectId,
    if (item['id'] != null) 'server_id': '${item['id']}',
    if (item['company_name'] != null) 'company_name': '${item['company_name']}',
    // Geometri hotspot (GeoJSON string) dari server → tombol "Lihat di Peta"
    // muncul & routing punya titik tujuan, sama seperti notifikasi push.
    if (item['map'] != null && '${item['map']}'.isNotEmpty)
      'map': '${item['map']}',
  };
  DateTime received;
  try {
    received = DateTime.parse('${item['created_at']}').toLocal();
  } catch (_) {
    received = DateTime.now();
  }
  return NotificationModel(
    id: stableNotificationId(data) ?? '${item['id']}',
    title: (item['title'] ?? '').toString(),
    body: (item['message'] ?? '').toString(),
    data: data,
    receivedAt: received,
    isRead: item['is_read'] == true,
  );
}

/// Item server yang BELUM ada di lokal (dedup by stable id).
List<NotificationModel> newServerItems(
    List<dynamic> items, Set<String> existingIds) {
  final result = <NotificationModel>[];
  for (final raw in items) {
    final model = notificationFromServerItem(Map<String, dynamic>.from(raw));
    if (existingIds.contains(model.id)) continue;
    result.add(model);
  }
  return result;
}

/// Baris lokal yang perlu DI-ENRICH `map`-nya dari server: id sudah ada lokal,
/// lokal belum punya `map`, server kini menyediakan `map`. Dibutuhkan karena
/// [newServerItems] melewati id yang sudah ada — notifikasi lama yang ter-sync
/// sebelum fitur ini takkan pernah dapat geometri tanpa enrich. isRead &
/// receivedAt LOKAL dipertahankan (read lokal bukan wewenang enrich ini).
List<NotificationModel> enrichableFromServer(
    List<dynamic> items, Map<String, NotificationModel> localById) {
  final out = <NotificationModel>[];
  for (final raw in items) {
    final server = notificationFromServerItem(Map<String, dynamic>.from(raw));
    final local = localById[server.id];
    if (local == null) continue;
    final localHasMap = local.data?.containsKey('map') ?? false;
    final serverHasMap = server.data?.containsKey('map') ?? false;
    if (!localHasMap && serverHasMap) {
      out.add(local.copyWith(
          data: {...?local.data, 'map': server.data!['map']}));
    }
  }
  return out;
}

/// Menarik inbox notifikasi dari server dan meng-upsert ke DB lokal —
/// menambal notifikasi yang push-nya tertunda/hilang (Doze). Push tetap jalan;
/// ini hanya jaring pengaman/rekonsiliasi.
class NotificationSyncService {
  static const String _lastSyncKey = 'notif_last_sync';
  // Sekali saja setelah update: abaikan `since` agar notifikasi lama ikut
  // tertarik & di-enrich map-nya (baris tanpa geometri dari sebelum fitur ini).
  static const String _mapBackfillKey = 'notif_map_backfill_v1';
  static const String endpoint = '/mobile/notifications/';

  final ApiService _api;
  final DatabaseService _db;
  final NotificationEventService _events;

  NotificationSyncService({
    ApiService? api,
    DatabaseService? db,
    NotificationEventService? events,
  })  : _api = api ?? ApiService(),
        _db = db ?? DatabaseService(),
        _events = events ?? NotificationEventService();

  /// Cursor inbox dari server (`next_cursor`, mobile/inbox_cursor.py). Menggantikan
  /// [_lastSyncKey] yang memakai jam HP dan bisa melewatkan notifikasi.
  static const String _cursorKey = 'notif_cursor';

  /// Id server yang sudah pernah diterima. Server mengirim ulang notifikasi beberapa menit
  /// terakhir; tanpa ini notifikasi yang sudah dihapus user muncul lagi.
  static const String _receivedKey = 'notif_received_ids';
  static const int _maxReceived = 500;

  /// Jam HP bisa lebih cepat dari server: peralihan dari [_lastSyncKey] mulai lebih awal.
  static const Duration _legacyMargin = Duration(minutes: 10);

  /// Batas halaman per refresh (200 notifikasi per halaman).
  static const int _maxPages = 50;

  /// Satu refresh berjalan untuk semua pemanggil (layar, auto-sync, FCM).
  static Future<List<NotificationModel>>? _inFlight;

  /// Naik saat logout. Refresh yang masih berjalan milik user sebelumnya: tidak boleh menulis lagi,
  /// karena cursor-nya membuat user berikutnya melewatkan notifikasi.
  static int _userGeneration = 0;

  static void resetForLogout() {
    _userGeneration++;
    _inFlight = null;
  }

  /// Sinkron; kembalikan jumlah notifikasi baru yang dimasukkan.
  Future<int> sync() async => (await refresh()).length;

  /// Ambil semua notifikasi yang belum ada di HP, halaman demi halaman, dan simpan.
  /// Mengembalikan notifikasi yang baru masuk (dedup per id). Gagal jaringan → berhenti
  /// tanpa melempar; cursor tetap di halaman terakhir yang sudah tersimpan.
  Future<List<NotificationModel>> refresh() {
    final running = _inFlight;
    if (running != null) return running;
    late final Future<List<NotificationModel>> next;
    next = _refresh().whenComplete(() {
      if (identical(_inFlight, next)) _inFlight = null;
    });
    _inFlight = next;
    return next;
  }

  Future<List<NotificationModel>> _refresh() async {
    final fresh = <NotificationModel>[];
    final generation = _userGeneration;
    bool loggedOut() => generation != _userGeneration;
    try {
      final prefs = await SharedPreferences.getInstance();
      var cursor = prefs.getString(_cursorKey);
      final start = cursor == null ? _legacyStart(prefs) : null;
      final localList = await _db.loadNotifications();
      final localById = {for (final n in localList) n.id: n};

      for (var i = 0; i < _maxPages; i++) {
        final query = {
          'after': cursor ?? '',
          if (cursor == null && start != null) 'since': start,
        };
        final resp = await _api.get(
            '$endpoint?${Uri(queryParameters: query).query}');
        if (loggedOut()) return const [];
        if (resp.statusCode == 400 &&
            resp.body.contains('invalid_cursor')) {
          await prefs.remove(_cursorKey);
          break;
        }
        if (resp.statusCode != 200) break;

        final body = jsonDecode(resp.body);
        if (body is! Map) break;
        final results =
            body['results'] is List ? body['results'] as List : const [];
        final received = prefs.getStringList(_receivedKey) ?? const <String>[];
        final page = newServerItems([
          for (final r in results)
            if (!received.contains('${r['id']}')) r
        ], localById.keys.toSet());
        for (final n in page) {
          await _db.saveNotification(n);
          if (loggedOut()) return const [];
          localById[n.id] = n;
        }
        fresh.addAll(page);
        final ids = {...received, for (final r in results) '${r['id']}'}.toList();
        await prefs.setStringList(_receivedKey,
            ids.sublist(ids.length > _maxReceived ? ids.length - _maxReceived : 0));
        for (final n in enrichableFromServer(results, localById)) {
          await _db.saveNotification(n);
          if (loggedOut()) return const [];
          localById[n.id] = n;
        }

        if (loggedOut()) return const [];
        final nextCursor = body['next_cursor'];
        if (nextCursor is! String || nextCursor.isEmpty) {
          // Backend lama: tidak kenal `after`, jadi penanda waktu tetap dipakai.
          await prefs.setString(_lastSyncKey, DateTime.now().toUtc().toIso8601String());
          await prefs.setBool(_mapBackfillKey, true);
          break;
        }
        cursor = nextCursor;
        await prefs.setString(_cursorKey, cursor);
        if (body['has_more'] != true) break;
      }
    } catch (e) {
      // Best-effort: jangan ganggu UI.
      logWarn('NotificationSyncService.refresh gagal: $e', tag: 'NOTIF');
    }
    if (fresh.isNotEmpty) _events.notifyNewNotification();
    return fresh;
  }

  /// Titik mulai sebelum ada cursor server: penanda lama (jam HP, dikurangi margin), atau 3 hari
  /// terakhir pada pemasangan baru.
  String _legacyStart(SharedPreferences prefs) {
    final backfillDone = prefs.getBool(_mapBackfillKey) ?? false;
    final legacy = backfillDone ? DateTime.tryParse(prefs.getString(_lastSyncKey) ?? '') : null;
    final start = legacy != null
        ? legacy.toUtc().subtract(_legacyMargin)
        : DateTime.now().toUtc().subtract(const Duration(days: 3));
    return start.toIso8601String();
  }

  /// Tandai sudah dibaca di server (best-effort). [serverId] dari
  /// `notification.data['server_id']`; null → dilewati.
  Future<void> markReadOnServer(String? serverId) async {
    if (serverId == null || serverId.isEmpty) return;
    try {
      await _api.post('$endpoint$serverId/read/');
    } catch (_) {/* best-effort */}
  }
}
