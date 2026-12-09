import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Token login di secure storage (tasks/spec-locimap-port.md P2).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secure = FlutterSecureStorage();
  final auth = AuthService();

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    auth.debugClearCache();
  });

  Future<SharedPreferences> legacyPrefs() async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'tok-old',
      'is_logged_in': true,
      'user_data': jsonEncode({'id': 'sari', 'username': 'sari', 'token': 'tok-old', 'scope': [4]}),
    });
    return SharedPreferences.getInstance();
  }

  test('an app updated from a version with the token in preferences stays signed in',
      () async {
    final prefs = await legacyPrefs();

    expect(await auth.getToken(), 'tok-old');
    expect(await secure.read(key: 'auth_token'), 'tok-old');
    expect(prefs.getString('auth_token'), isNull);
    expect(prefs.getString('user_data'), isNot(contains('tok-old')));

    auth.debugClearCache();
    final user = await auth.getUser();
    expect(user?.username, 'sari');
    expect(user?.token, 'tok-old');
    expect(user?.scope, [4]);
  });

  // Review #4: hanya versi lama yang menulis token ke preferences (versi ini memindahkannya lalu
  // menghapusnya), jadi token di sana selalu lebih baru: downgrade, login user lain, lalu upgrade.
  test('a token written by an older version after a downgrade replaces the stored one',
      () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-a'});
    final prefs = await legacyPrefs(); // user lain login di versi lama: tok-old

    expect(await auth.getToken(), 'tok-old');
    expect(await secure.read(key: 'auth_token'), 'tok-old');
    expect(prefs.getString('auth_token'), isNull);

    auth.debugClearCache();
    expect((await auth.getUser())?.token, 'tok-old');
  });

  test('logout removes the token from secure storage and preferences',
      () async {
    final prefs = await legacyPrefs();
    await auth.getToken();

    await auth.logout();

    expect(await secure.read(key: 'auth_token'), isNull);
    expect(prefs.getString('auth_token'), isNull);
    auth.debugClearCache();
    expect(await auth.getToken(), isNull);
  });

  test('an unreadable secure store means signed out, not a crash', () async {
    await legacyPrefs();
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'tok-new'});
    AuthService.secureStorage = const _BrokenStorage();
    addTearDown(() => AuthService.secureStorage = AuthService.defaultSecureStorage);

    expect(await auth.getToken(), isNull);
  });
}

class _BrokenStorage extends FlutterSecureStorage {
  const _BrokenStorage();
  @override
  Future<String?> read({required String key, AppleOptions? iOptions, AndroidOptions? aOptions,
          LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions, WindowsOptions? wOptions}) =>
      throw Exception('keystore lost');
  @override
  Future<void> write({required String key, required String? value, AppleOptions? iOptions,
          AndroidOptions? aOptions, LinuxOptions? lOptions, WebOptions? webOptions, AppleOptions? mOptions,
          WindowsOptions? wOptions}) =>
      throw Exception('keystore lost');
}
