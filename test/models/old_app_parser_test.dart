import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/sync_service.dart';

/// tasks/spec-sync.md aturan bersama no. 3: server boleh menambah key baru di
/// JSON untuk semua app. Parser app (juga versi 4.6.3, kode yang sama) harus
/// menerima key tambahan dan nilai status yang belum dikenal tanpa error.
void main() {
  final record = {
    'id': 'g1',
    'projectId': 'p1',
    'collectedBy': 'budi',
    'formData': {'AFD_NAME': 'OJ'},
    'points': [
      {'latitude': -2.5, 'longitude': 112.5, 'timestamp': '2026-12-01T01:00:00Z'}
    ],
    'createdAt': '2026-12-01T01:00:00Z',
    'updatedAt': '2026-12-02T01:00:00Z',
    // Key dari fitur sync lanjutan:
    'formVersion': 3,
    'verificationStatus': 'rejected',
    'verificationNote': 'Foto buram',
    'validationErrors': ['x'],
    'isDeleted': false,
    'somethingFromTheFuture': {'a': 1},
  };

  test('record dengan key baru tetap terbaca', () {
    final g = GeoData.fromJson(record);
    expect(g.id, 'g1');
    expect(g.formData['AFD_NAME'], 'OJ');
  });

  test('project dengan key baru tetap terbaca', () {
    final p = SyncService.parseProjectFromServer({
      'id': 'p1',
      'name': 'Kebun',
      'geometryType': 'point',
      'formFields': [],
      'createdAt': '2026-12-01T01:00:00Z',
      'updatedAt': '2026-12-02T01:00:00Z',
      'formVersion': 3,
      'accessLost': 'not_member',
    });
    expect(p.id, 'p1');
  });
}
