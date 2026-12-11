import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/location_service_v2.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('shouldUseLiveEmlidPoint', () {
    test('true bila Emlid dipilih, konek, streaming, dan ada titik live', () {
      expect(
        shouldUseLiveEmlidPoint(
          provider: LocationProvider.emlid,
          isConnected: true,
          isStreaming: true,
          hasLastEmlidPoint: true,
        ),
        isTrue,
      );
    });

    test('false bila belum ada titik Emlid live (jangan pakai prefs phone)', () {
      expect(
        shouldUseLiveEmlidPoint(
          provider: LocationProvider.emlid,
          isConnected: true,
          isStreaming: true,
          hasLastEmlidPoint: false,
        ),
        isFalse,
      );
    });

    test('false bila Emlid stale / tidak streaming', () {
      expect(
        shouldUseLiveEmlidPoint(
          provider: LocationProvider.emlid,
          isConnected: true,
          isStreaming: false,
          hasLastEmlidPoint: true,
        ),
        isFalse,
      );
    });

    test('false bila provider phone', () {
      expect(
        shouldUseLiveEmlidPoint(
          provider: LocationProvider.phone,
          isConnected: true,
          isStreaming: true,
          hasLastEmlidPoint: true,
        ),
        isFalse,
      );
    });
  });

  group('migrateRtkQuality', () {
    Future<FixQuality> load(LocationProvider p, FixQuality q) async =>
        migrateRtkQuality(await SharedPreferences.getInstance(), p, q);

    test('pengguna lama Phone RTK + Fix diturunkan sekali saja', () async {
      SharedPreferences.setMockInitialValues({'fix_quality': 3});
      expect(await load(LocationProvider.rawGnss, FixQuality.fix), FixQuality.any);
      expect((await SharedPreferences.getInstance()).getInt('fix_quality'),
          FixQuality.any.index);
      expect(await load(LocationProvider.rawGnss, FixQuality.fix), FixQuality.fix);
    });

    test('Corrected bawaan lama tidak lagi bisa dicapai Float: diganti sekali saja',
        () async {
      SharedPreferences.setMockInitialValues(
          {'fix_quality': 4, 'phone_rtk_accepts_float_v1': true});
      expect(await load(LocationProvider.rawGnss, FixQuality.corrected), FixQuality.any);
      expect((await SharedPreferences.getInstance()).getInt('fix_quality'),
          FixQuality.any.index);
      expect(await load(LocationProvider.rawGnss, FixQuality.corrected),
          FixQuality.corrected, reason: 'dipilih user sesudahnya');
    });

    test('Corrected untuk Emlid tidak disentuh', () async {
      SharedPreferences.setMockInitialValues({'phone_rtk_accepts_float_v1': true});
      expect(await load(LocationProvider.emlid, FixQuality.corrected),
          FixQuality.corrected);
    });

    test('instalasi baru: Fix yang dipilih kemudian tidak diubah', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await load(LocationProvider.phone, FixQuality.any), FixQuality.any);
      expect(await load(LocationProvider.rawGnss, FixQuality.fix), FixQuality.fix);
    });
  });

  group('phoneFixTier', () {
    test('akurasi <= goodFix → autonomous', () {
      expect(phoneFixTier(15, 20), 'autonomous');
      expect(phoneFixTier(20, 20), 'autonomous');
    });
    test('akurasi > goodFix → null (tak layak)', () {
      expect(phoneFixTier(35, 20), isNull);
    });
  });

  group('meetsFixRequirement', () {
    test('any selalu terpenuhi', () {
      expect(meetsFixRequirement(FixQuality.any, null), isTrue);
      expect(meetsFixRequirement(FixQuality.any, 'autonomous'), isTrue);
    });
    test('autonomous terpenuhi hanya bila tier autonomous+', () {
      expect(meetsFixRequirement(FixQuality.autonomous, 'autonomous'), isTrue);
      expect(meetsFixRequirement(FixQuality.autonomous, null), isFalse);
    });
    test('float/fix tak pernah terpenuhi oleh phone (autonomous)', () {
      expect(meetsFixRequirement(FixQuality.float, 'autonomous'), isFalse);
      expect(meetsFixRequirement(FixQuality.fix, 'autonomous'), isFalse);
      for (final q in ['dgps', 'float', 'fix']) {
        expect(meetsFixRequirement(FixQuality.corrected, q), isTrue);
      }
      expect(meetsFixRequirement(FixQuality.corrected, 'autonomous'), isFalse);
      expect(meetsFixRequirement(FixQuality.corrected, 'float', accuracy: 2.5), isFalse);
      expect(meetsFixRequirement(FixQuality.corrected, 'fix', accuracy: 2.5), isTrue);
      expect(meetsFixRequirement(FixQuality.float, 'float', accuracy: 2.5), isTrue);
      expect(FixQuality.corrected.index, 4, reason: 'indeks tersimpan di prefs');
      expect(qualityForProvider(LocationProvider.rawGnss, FixQuality.fix),
          FixQuality.any);
      expect(qualityForProvider(LocationProvider.phone, FixQuality.corrected),
          FixQuality.any);
      expect(qualityForProvider(LocationProvider.emlid, FixQuality.fix),
          FixQuality.fix);
    });
  });
}
