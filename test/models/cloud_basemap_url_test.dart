import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/config/api_config.dart';
import 'package:geoform_app/models/basemap_model.dart';
import 'package:geoform_app/models/cloud_basemap_model.dart';

/// URL tile basemap cloud dibangun dari akar API app (proxyPath dari server),
/// bukan dari host request di server — supaya benar lewat gateway
/// apis.tap-agri.com/terestria/* → /mobile/*.
const _tile = '/tms/tile/geoportal/fu_ebl_2025/+4326/{z}/{x}/{y}.png';

Map<String, dynamic> _json({String? proxyPath, String host = 'https://django.tap-agri.com'}) => {
      'id': 7,
      'code': 'fu-ebl',
      'name': 'FU EBL',
      'description': '',
      'company': {'id': 3, 'name': 'PT A', 'group': 'G'},
      'tmsUrl': 'http://portal-gis.tap-agri.com$_tile',
      'proxyUrl': '$host/mobile/proxy?tile=$_tile',
      if (proxyPath != null) 'proxyPath': proxyPath,
      'minZoom': 10,
      'maxZoom': 20,
    };

void main() {
  test('proxyPath dari server → URL tile di akar API app', () {
    final b = CloudBasemap.fromJson(_json(proxyPath: '/proxy?tile=$_tile'));
    expect(b.tileUrlTemplate, '${ApiConfig.apiRoot}/proxy?tile=$_tile');
  });

  test('server lama tanpa proxyPath: proxyUrl diarahkan ke akar API', () {
    final b = CloudBasemap.fromJson(_json(host: 'https://apis.tap-agri.com'));
    expect(b.tileUrlTemplate, '${ApiConfig.apiRoot}/proxy?tile=$_tile');
  });

  test('toJson membawa proxyPath', () {
    final b = CloudBasemap.fromJson(_json(proxyPath: '/proxy?tile=$_tile'));
    expect(CloudBasemap.fromJson(b.toJson()).tileUrlTemplate, b.tileUrlTemplate);
  });

  test('basemap tersimpan dengan proxyUrl lama dianggap sudah ditambahkan', () {
    final saved = Basemap(
      id: 's1',
      name: 'FU EBL',
      type: BasemapType.custom,
      urlTemplate: 'https://django.tap-agri.com/mobile/proxy?tile=$_tile',
    );
    final b = CloudBasemap.fromJson(_json(proxyPath: '/proxy?tile=$_tile'));
    expect(isBasemapUrlAdded([saved], b.tileUrlTemplate), isTrue);
  });
}
