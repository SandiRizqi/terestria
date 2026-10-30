import 'dart:convert';
import 'api_service.dart';
import '../config/api_config.dart';

import '../utils/app_logger.dart';
/// Model untuk hasil search user
class UserSearchResult {
  final int id;
  final String username;
  final String firstName;
  final String lastName;
  final String email;

  UserSearchResult({
    required this.id,
    required this.username,
    required this.firstName,
    required this.lastName,
    required this.email,
  });

  factory UserSearchResult.fromJson(Map<String, dynamic> json) {
    return UserSearchResult(
      id: json['id'] as int,
      username: json['username'] as String,
      firstName: json['first_name'] as String? ?? '',
      lastName: json['last_name'] as String? ?? '',
      email: json['email'] as String? ?? '',
    );
  }

  String get displayName {
    final full = '${firstName.trim()} ${lastName.trim()}'.trim();
    return full.isEmpty ? username : full;
  }
}

class CollectorService {
  final ApiService _apiService = ApiService();

  static final CollectorService _instance = CollectorService._internal();
  factory CollectorService() => _instance;
  CollectorService._internal();

  /// Search users by username query
  /// GET /mobile/users/search/?q={query}
  Future<List<UserSearchResult>> searchUsers(String query) async {
    if (query.trim().isEmpty) return [];

    try {
      final response = await _apiService.get(
        '${ApiConfig.userSearchEndpoint}?q=${Uri.encodeComponent(query.trim())}',
      );

      if (_apiService.isSuccess(response)) {
        final json = jsonDecode(response.body);
        if (json['success'] == true && json['data'] is List) {
          return (json['data'] as List)
              .map((item) => UserSearchResult.fromJson(item as Map<String, dynamic>))
              .toList();
        }
      }
      return [];
    } catch (e) {
      logWarn('Error searching users: $e', tag: 'CLOUD');
      return [];
    }
  }

  /// Update collectors list for a project
  /// PATCH /mobile/projects/{projectId}/ dengan body {"collectors": [...usernames]}
  /// Hanya boleh dipanggil oleh created_by project
  Future<CollectorUpdateResult> updateCollectors(
    String projectId,
    List<String> collectors,
  ) async {
    try {
      final response = await _apiService.patch(
        '${ApiConfig.syncProjectEndpoint}$projectId/',
        body: {'collectors': collectors},
      );

      if (_apiService.isSuccess(response)) {
        return CollectorUpdateResult(success: true);
      }
      // Tercatat di log diagnostik (Export log) agar kegagalan di HP bisa
      // dilacak; hanya status & cuplikan respons, tanpa header/token.
      logWarn(
          'Update collectors $projectId failed: HTTP ${response.statusCode} '
          '${_snippet(response.body)}',
          tag: 'CLOUD');
      return CollectorUpdateResult(
        success: false,
        statusCode: response.statusCode,
        message: collectorSaveErrorMessage(response.statusCode, response.body),
      );
    } on ApiException catch (e) {
      logWarn('Update collectors $projectId failed: $e', tag: 'CLOUD');
      final status = e.isConnectionError ? null : e.statusCode;
      return CollectorUpdateResult(
        success: false,
        statusCode: status,
        message: collectorSaveErrorMessage(status, null),
      );
    } catch (e) {
      logWarn('Update collectors $projectId failed: $e', tag: 'CLOUD');
      return CollectorUpdateResult(
        success: false,
        message: collectorSaveErrorMessage(null, null),
      );
    }
  }

  static String _snippet(String body) =>
      body.length <= 200 ? body : '${body.substring(0, 200)}…';
}

/// Pesan untuk user saat simpan collectors gagal. [statusCode] null = tidak
/// sampai ke server (koneksi/timeout).
String collectorSaveErrorMessage(int? statusCode, String? body) {
  switch (statusCode) {
    case null:
      return 'No connection to the server. Check your internet and try again.';
    case 401:
      return 'Your session has expired. Sign in again to continue.';
    case 403:
      return 'Only the project creator can change its collectors.';
    case 404:
      return 'This project is not on the server yet. Sync the project, then '
          'save the collectors again.';
  }
  final serverMessage = _serverMessage(body);
  return serverMessage ?? 'Failed to update collectors (HTTP $statusCode).';
}

String? _serverMessage(String? body) {
  if (body == null || body.isEmpty) return null;
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map) {
      final message = decoded['message'] ?? decoded['detail'];
      if (message is String && message.trim().isNotEmpty) return message;
    }
  } catch (_) {
    // Bukan JSON (mis. halaman HTML proxy) → pesan umum.
  }
  return null;
}

class CollectorUpdateResult {
  final bool success;
  final String? message;

  /// Status HTTP bila server menjawab; null bila koneksi gagal.
  final int? statusCode;

  CollectorUpdateResult({required this.success, this.message, this.statusCode});

  /// Server belum mengenal project ini (belum pernah di-sync).
  bool get isNotOnServer => !success && statusCode == 404;
}
