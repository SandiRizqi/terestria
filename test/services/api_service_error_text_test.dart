import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/api_service.dart';
import 'package:geoform_app/utils/ui_feedback.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Pesan error yang bisa sampai ke layar tidak boleh memuat alamat backend.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final backend = Uri.parse('https://apis.example-backend.com/terestria/mobile/projects/');

  void expectNoAddress(String text) {
    expect(text, isNot(contains('example-backend')));
    expect(text, isNot(contains('http')));
  }

  test('ApiException dari error jaringan lain tidak memuat URL', () async {
    final api = ApiService.forTest(
      client: MockClient((_) async =>
          throw http.ClientException('Connection terminated during handshake', backend)),
    );
    final e = await api.get('/projects/').then<Object?>((_) => null, onError: (e) => e);
    expect(e, isA<ApiException>());
    expectNoAddress((e as ApiException).message);
    expectNoAddress(friendlyErrorMessage(e));
  });

  test('parseResponse tidak menyalin body server ke pesan', () {
    final api = ApiService.forTest(client: MockClient((_) async => http.Response('', 200)));
    final resp = http.Response('<html>nginx at https://apis.example-backend.com</html>', 502);
    expect(() => api.parseResponse(resp),
        throwsA(isA<ApiException>().having((e) => e.message, 'message',
            isNot(contains('example-backend')))));
  });

  test('pesan ramah untuk error koneksi tidak memuat host', () {
    expectNoAddress(friendlyErrorMessage(
        const SocketException("Failed host lookup: 'apis.example-backend.com'")));
    expectNoAddress(friendlyErrorMessage(ApiException('No connection to the server',
        isConnectionError: true)));
    expect(friendlyErrorMessage(ApiException('x', isConnectionError: true)),
        startsWith('No connection'));
  });
}
