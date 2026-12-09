import 'dart:async';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Semua test: token login (secure storage, tasks/spec-locimap-port.md P2) disimpan di memori.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  FlutterSecureStorage.setMockInitialValues({});
  await testMain();
}
