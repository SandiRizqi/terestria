import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../config/api_config.dart';
import '../models/record_history.dart';
import '../utils/app_logger.dart';
import 'api_service.dart';

/// Hasil ambil riwayat: [HistoryState.unsupported] = server lama (404), bagian disembunyikan.
enum HistoryState { loaded, offline, unsupported, error }

class RecordHistoryResult {
  final HistoryState state;
  final List<RecordHistoryEntry> entries;
  const RecordHistoryResult(this.state, [this.entries = const []]);
}

/// Riwayat titik dari server (tasks/spec-sync-record-history.md). Tidak disimpan di HP.
class RecordHistoryService {
  RecordHistoryService({ApiService? api}) : _api = api ?? ApiService();
  final ApiService _api;

  Future<RecordHistoryResult> fetch(String geoDataId) async {
    try {
      final response = await _api.get('${ApiConfig.syncDataEndpoint}$geoDataId/history/');
      if (response.statusCode == 404) {
        return const RecordHistoryResult(HistoryState.unsupported);
      }
      if (response.statusCode != 200) {
        return const RecordHistoryResult(HistoryState.error);
      }
      final body = jsonDecode(response.body);
      final rows = body is Map ? body['history'] : null;
      if (rows is! List) return const RecordHistoryResult(HistoryState.error);
      return RecordHistoryResult(HistoryState.loaded, [
        for (final r in rows)
          if (r is Map) RecordHistoryEntry.fromJson(Map<String, dynamic>.from(r))
      ]);
    } on SocketException {
      return const RecordHistoryResult(HistoryState.offline);
    } on TimeoutException {
      return const RecordHistoryResult(HistoryState.offline);
    } catch (e, st) {
      logError('Could not load history of $geoDataId', tag: 'HISTORY', error: e, stack: st);
      return const RecordHistoryResult(HistoryState.error);
    }
  }
}
