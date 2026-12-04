import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/tile_cache_sqlite_service.dart';

void main() {
  late Directory dir;

  setUp(() async => dir = await Directory.systemTemp.createTemp('tile_cache_delete_'));
  tearDown(() => dir.delete(recursive: true));

  Future<void> touch(String name) => File('${dir.path}/$name').writeAsBytes([1]);

  test('deletes every database file of a prefix, including WAL/SHM and old versions', () async {
    for (final n in [
      'tiles_pdftile_a_v1.db',
      'tiles_pdftile_a_v1.db-wal',
      'tiles_pdftile_a_v1.db-shm',
      'tiles_pdftile_a_v0.db',
      'tiles_pdftile_ab_v1.db',
      'tiles_osm.db',
    ]) {
      await touch(n);
    }
    final deleted = await TileCacheSqliteService.deleteDbFilesIn(dir, 'pdftile_a_');
    expect(deleted.toSet(), {
      'tiles_pdftile_a_v1.db',
      'tiles_pdftile_a_v1.db-wal',
      'tiles_pdftile_a_v1.db-shm',
      'tiles_pdftile_a_v0.db',
    });
    final left = dir.listSync().map((e) => e.uri.pathSegments.last).toSet();
    expect(left, {'tiles_pdftile_ab_v1.db', 'tiles_osm.db'});
  });

  test('a missing cache folder deletes nothing', () async {
    final none = Directory('${dir.path}/nope');
    expect(await TileCacheSqliteService.deleteDbFilesIn(none, 'pdftile_a_'), isEmpty);
  });

  test('an empty prefix is refused (would delete every cache)', () async {
    await expectLater(TileCacheSqliteService.deleteDbFilesIn(dir, ''), throwsArgumentError);
  });
}
