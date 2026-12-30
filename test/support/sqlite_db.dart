import 'dart:io';

import 'package:geoform_app/models/geo_data_model.dart';
import 'package:geoform_app/services/database_service.dart';
import 'package:geoform_app/services/geo_data_store.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'schema_v8.dart';

/// SQLite sungguhan (FFI) untuk test DB (tasks/spec-locimap-port.md P4). Setiap pemanggilan memberi
/// folder DB baru dan menutup koneksi [DatabaseService] sebelumnya, jadi test tidak berbagi data.
Future<Directory> useTestSqlite() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await DatabaseService().close();
  final dir = await Directory.systemTemp.createTemp('terestria_db');
  await databaseFactory.setDatabasesPath(dir.path);
  return dir;
}

/// Baris `geo_data` untuk skema v8 beku: [DatabaseService.geoDataToRow] tanpa kolom sesudah v9.
Map<String, Object?> v8GeoDataRow(GeoData g) => DatabaseService.geoDataToRow(g)
  ..removeWhere((k, _) => GeoDataStore.columnsAddedAfterV9.contains(k));

/// Path berkas DB utama app di folder test saat ini.
Future<String> appDatabasePath() async =>
    p.join(await databaseFactory.getDatabasesPath(), DatabaseService.databaseName);

/// Buat DB app versi 8 (skema beku [schemaV8]) dan isi lewat [seed]. DB ditutup setelahnya, jadi
/// `DatabaseService().database` berikutnya menjalankan upgrade.
Future<void> createV8Database(Future<void> Function(Database db) seed) async {
  final db = await databaseFactory.openDatabase(await appDatabasePath(),
      options: OpenDatabaseOptions(
        version: 8,
        onCreate: (db, _) => createV8Schema(db),
      ));
  await seed(db);
  await db.close();
}

/// Tabel dan index skema v8 beku.
Future<void> createV8Schema(Database db) async {
  for (final sql in schemaV8) {
    await db.execute(sql);
  }
}
