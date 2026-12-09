import 'dart:io';

import 'package:geoform_app/services/database_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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

/// Path berkas DB utama app di folder test saat ini.
Future<String> appDatabasePath() async =>
    p.join(await databaseFactory.getDatabasesPath(), DatabaseService.databaseName);
