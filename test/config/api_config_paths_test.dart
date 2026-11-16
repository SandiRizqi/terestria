import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/config/api_config.dart';

/// App memanggil semua endpoint backend lewat /mobile/* (web memakai path
/// lama: /loginldap/, /uploadfile/, /api/palmanalisis/*).
void main() {
  test('semua endpoint backend berawalan /mobile/', () {
    final endpoints = <String>[
      ApiConfig.syncDataEndpoint,
      ApiConfig.syncProjectEndpoint,
      ApiConfig.userSearchEndpoint,
      ApiConfig.uploadFileEndpoint,
      ApiConfig.connectionCheckEndpoint,
      ApiConfig.analysisTypesEndpoint,
      ApiConfig.analysisCompaniesEndpoint('kerapatan'),
      ApiConfig.analysisFilesEndpoint('kerapatan', 20),
      ApiConfig.analysisFileDetailEndpoint(12),
      ApiConfig.roadsCompaniesEndpoint,
      ApiConfig.roadsOsmEndpoint,
      ApiConfig.fcmTokenRegisterEndpoint,
      ApiConfig.fcmTokenListEndpoint,
      ApiConfig.fcmTokenDeactivateByDeviceEndpoint,
      ApiConfig.fcmTokenDeactivateAllEndpoint,
    ];
    for (final e in endpoints) {
      expect(e, startsWith('/mobile/'), reason: e);
    }
  });

  test('login lewat /mobile/loginldap/', () {
    expect(ApiConfig.authUrl, ApiConfig.url('/mobile/loginldap/'));
  });

  // Akar API: endpoint tetap ditulis '/mobile/…' dan '/mobile' diganti akar
  // API (sekarang gateway apis.tap-agri.com/terestria/mobile).
  group('akar API', () {
    // Gateway apis.tap-agri.com meneruskan /terestria/* ke root Django, jadi
    // akar API = /terestria/mobile (dicek 2026-11-16: semua endpoint sampai).
    test('app memakai gateway apis.tap-agri.com/terestria/mobile', () {
      const gw = 'https://apis.tap-agri.com/terestria/mobile';
      expect(ApiConfig.apiRoot, gw);
      expect(ApiConfig.url(ApiConfig.syncProjectEndpoint), '$gw/projects/');
      expect(ApiConfig.url(ApiConfig.connectionCheckEndpoint), '$gw/');
      expect(ApiConfig.authUrl, '$gw/loginldap/');
      expect(ApiConfig.url(ApiConfig.uploadFileEndpoint), '$gw/uploadfile/');
      expect(ApiConfig.url(ApiConfig.analysisTypesEndpoint),
          '$gw/palmanalisis/types/');
    });

    test('lewat gateway: /mobile diganti /terestria', () {
      const gw = 'https://apis.tap-agri.com/terestria';
      expect(ApiConfig.urlFor(gw, '/mobile/projects/'), '$gw/projects/');
      expect(ApiConfig.urlFor(gw, '/mobile/loginldap/'), '$gw/loginldap/');
      expect(ApiConfig.urlFor(gw, '/mobile/palmanalisis/files/12/'),
          '$gw/palmanalisis/files/12/');
      expect(ApiConfig.urlFor(gw, '/mobile/geodata/by-project/?project_id=p1&page=2'),
          '$gw/geodata/by-project/?project_id=p1&page=2');
      expect(ApiConfig.urlFor(gw, '/mobile/'), '$gw/');
    });

    test('URL tile proxy basemap cloud mengikuti akar API', () {
      const gw = 'https://apis.tap-agri.com/terestria';
      const tile = '/tms/tile/geoportal/fu_ebl_2025/+4326/{z}/{x}/{y}.png';
      // Dari proxyPath server (baru).
      expect(ApiConfig.urlFor(gw, '/mobile/proxy?tile=$tile'),
          '$gw/proxy?tile=$tile');
      // Basemap tersimpan dengan proxyUrl lama (host apa pun) ditulis ulang.
      expect(
          ApiConfig.tileUrlFor(
              gw, 'https://django.tap-agri.com/mobile/proxy?tile=$tile'),
          '$gw/proxy?tile=$tile');
      // URL tile lain tidak diubah.
      const osm = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
      expect(ApiConfig.tileUrlFor(gw, osm), osm);
      expect(ApiConfig.tileUrlFor(gw, 'overlay://abc'), 'overlay://abc');
    });
  });

  test('analysis report memakai /mobile/palmanalisis/', () {
    expect(ApiConfig.analysisTypesEndpoint, '/mobile/palmanalisis/types/');
    expect(ApiConfig.analysisFileDetailEndpoint(12),
        '/mobile/palmanalisis/files/12/');
  });

  // Semua URL backend lewat ApiConfig.url/tileUrl, supaya pindah ke gateway
  // cukup mengganti ApiConfig.apiRoot.
  test('kode app tidak memakai ApiConfig.baseUrl langsung', () {
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      if (f.path.replaceAll(r'\', '/').endsWith('lib/config/api_config.dart')) {
        continue;
      }
      final src = f.readAsStringSync();
      if (src.contains('ApiConfig.baseUrl')) offenders.add(f.path);
    }
    expect(offenders, isEmpty);
  });
}
