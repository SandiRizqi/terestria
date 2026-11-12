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
    expect(ApiConfig.authUrl, '${ApiConfig.baseUrl}/mobile/loginldap/');
  });

  test('analysis report memakai /mobile/palmanalisis/', () {
    expect(ApiConfig.analysisTypesEndpoint, '/mobile/palmanalisis/types/');
    expect(ApiConfig.analysisFileDetailEndpoint(12),
        '/mobile/palmanalisis/files/12/');
  });
}
