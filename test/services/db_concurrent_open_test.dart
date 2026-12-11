import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/database_service.dart';

import '../support/sqlite_db.dart';

/// Saat app baru dibuka beberapa bagian (migrasi foto, project, sesi tracking)
/// meminta DB bersamaan. Dulu koneksi utama bisa ikut tertutup, sehingga semua
/// baca/simpan gagal "database_closed" sampai app dibuka ulang.
void main() {
  setUp(useTestSqlite);

  Future<void> expectUsable() async {
    final service = DatabaseService();
    final dbs = await Future.wait([
      for (var i = 0; i < 5; i++)
        Future<void>.delayed(Duration(milliseconds: i * 3))
            .then((_) => service.database),
    ]);
    expect(dbs.toSet(), hasLength(1));
    expect(dbs.first.isOpen, isTrue);
    expect(await service.loadProjects(), isEmpty);
    expect((await (await service.database).query('tracking_sessions')), isEmpty);
  }

  test('instal baru: permintaan bersamaan memakai satu koneksi yang hidup',
      expectUsable);

  test('DB sudah ada: sama', () async {
    await DatabaseService().database;
    await DatabaseService().close();
    await expectUsable();
  });

  test('membuka gagal sekali tidak membuat DB macet', () async {
    DatabaseService.debugBeforeOpen = () => throw StateError('penuh');
    addTearDown(() => DatabaseService.debugBeforeOpen = null);
    await expectLater(DatabaseService().database, throwsStateError);
    DatabaseService.debugBeforeOpen = null;
    await expectUsable();
  });
}
