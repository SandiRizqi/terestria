import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/models/project_model.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/tracking/session_repository.dart';
import 'package:geoform_app/services/tracking/tracking_session.dart';

import '../../support/sqlite_db.dart';

final _start = DateTime(2026, 12, 31, 8);
DateTime _at(int minutes) => _start.add(Duration(minutes: minutes));

final _project = Project(
    id: 'p1',
    name: 'Batas blok',
    description: '',
    geometryType: GeometryType.line,
    formFields: const [],
    createdAt: _start,
    updatedAt: _start);

void main() {
  late DateTime now;
  TrackingSession session() =>
      TrackingSession(project: _project, startedAt: _start, now: () => now);

  test('waktu jeda tidak dihitung, dan draft berhenti menghitung', () {
    final s = session();
    expect(s.recordedAt(_at(10)), const Duration(minutes: 10));
    now = _at(10);
    s.state = SessionState.paused;
    expect(s.recordedAt(_at(70)), const Duration(minutes: 10));
    now = _at(70);
    s.state = SessionState.recording;
    expect(s.recordedAt(_at(75)), const Duration(minutes: 15));
    now = _at(75);
    s.state = SessionState.pendingSave;
    expect(s.recordedAt(_at(500)), const Duration(minutes: 15));
  });

  test('app mati saat merekam: waktu mati tidak dihitung setelah dipulihkan', () {
    final row = {
      ...SessionRepository.sessionRow(session()),
      'recordedMs': const Duration(minutes: 20).inMilliseconds,
    };
    final restored = SessionRepository.sessionFromRow(row, const []);
    restored.state = SessionState.paused;
    expect(restored.recordedAt(DateTime.now()), const Duration(minutes: 20));
  });

  test('sesi dari versi lama: sampai titik terakhir', () {
    final row = {...SessionRepository.sessionRow(session())}..remove('recordedMs');
    final restored = SessionRepository.sessionFromRow(
        row, [GeoPoint(latitude: -6, longitude: 106, timestamp: _at(12))]);
    expect(restored.recordedAt(_at(900)), const Duration(minutes: 12));
  });

  group('database', () {
    setUp(useTestSqlite);

    test('upgrade ke v13 menambah kolom, dan lama merekam tersimpan', () async {
      final service = DatabaseService();
      final raw = await service.database;
      await raw.execute('ALTER TABLE tracking_sessions DROP COLUMN recordedMs');
      await raw.execute('PRAGMA user_version = 12');
      await service.close();

      now = _at(10);
      final s = session()..state = SessionState.paused;
      await SessionRepository(service).upsertSession(s);
      final row = (await (await service.database).query('tracking_sessions')).single;
      expect(row['recordedMs'], const Duration(minutes: 10).inMilliseconds);
    });
  });
}
