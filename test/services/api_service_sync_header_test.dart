import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// tasks/spec-sync-sync-compat.md: server hanya memberi perilaku sync baru
/// kepada app yang mengirim `X-Terestria-Sync`. App lama tidak mengirimnya.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('setiap request membawa versi sync', () async {
    final seen = <String, String?>{};
    final api = ApiService.forTest(
      client: MockClient((req) async {
        seen[req.method] = req.headers[ApiService.syncHeader];
        return http.Response('{}', 200);
      }),
    );
    await api.get('/mobile/geodata/by-project/');
    await api.post('/mobile/geodata/', body: {'id': 'g'});
    await api.put('/mobile/geodata/g/', body: {});
    await api.delete('/mobile/geodata/g/');
    expect(seen, {
      'GET': '${ApiService.syncLevel}',
      'POST': '${ApiService.syncLevel}',
      'PUT': '${ApiService.syncLevel}',
      'DELETE': '${ApiService.syncLevel}',
    });
    expect(ApiService.syncLevel, 2);
  });
}
