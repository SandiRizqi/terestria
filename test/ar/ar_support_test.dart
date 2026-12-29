import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_platform.dart';
import 'package:geoform_app/services/ar/ar_support.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  void native(String? answer) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel(ArPlatform.channelName), answer == null ? null : (_) async => answer);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('hanya HP yang mendukung mendapat tombol', () async {
    for (final (answer, shown) in [
      ('unsupported', false),
      ('unknown', false),
      (null, false),
      ('needsInstall', true),
    ]) {
      native(answer);
      expect(await ArSupport.check(), shown, reason: '$answer');
    }
  });

  test('jawaban mendukung tetap berlaku saat offline', () async {
    native('supported');
    expect(await ArSupport.check(), isTrue);
    native('unknown');
    expect(await ArSupport.check(), isTrue);
  });
}
