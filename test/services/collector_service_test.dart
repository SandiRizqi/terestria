import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/collector_service.dart';

void main() {
  group('collectorSaveErrorMessage', () {
    test('404: project belum ada di server', () {
      expect(
        collectorSaveErrorMessage(404, '{"detail": "Not found."}'),
        'This project is not on the server yet. Sync the project, then '
        'save the collectors again.',
      );
    });

    test('403: bukan pembuat project', () {
      expect(
        collectorSaveErrorMessage(403, '{"error_code": "not_project_owner"}'),
        'Only the project creator can change its collectors.',
      );
    });

    test('401: sesi habis', () {
      expect(collectorSaveErrorMessage(401, ''),
          'Your session has expired. Sign in again to continue.');
    });

    test('tanpa status (koneksi gagal)', () {
      expect(collectorSaveErrorMessage(null, null),
          'No connection to the server. Check your internet and try again.');
    });

    test('status lain: pakai pesan server bila ada', () {
      expect(collectorSaveErrorMessage(400, '{"message": "Unknown user: budi"}'),
          'Unknown user: budi');
      expect(collectorSaveErrorMessage(400, '{"detail": "Bad data"}'),
          'Bad data');
    });

    test('status lain tanpa pesan terbaca: pesan umum + kode', () {
      expect(collectorSaveErrorMessage(500, '<html>oops</html>'),
          'Failed to update collectors (HTTP 500).');
      expect(collectorSaveErrorMessage(502, ''),
          'Failed to update collectors (HTTP 502).');
    });
  });

  test('CollectorUpdateResult membawa status dan isNotOnServer', () {
    final notFound = CollectorUpdateResult(success: false, statusCode: 404);
    expect(notFound.isNotOnServer, isTrue);
    expect(CollectorUpdateResult(success: false, statusCode: 403).isNotOnServer,
        isFalse);
    expect(CollectorUpdateResult(success: true).isNotOnServer, isFalse);
  });
}
