import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:geoform_app/services/api_service.dart';

/// Respons besar (push mengembalikan record lengkap; halaman pull berisi
/// record tracking 3,7 MB) di sinyal lemah bisa butuh menit. Timeout dihitung
/// sampai header respons saja; body dibaca dengan timeout IDLE yang di-reset
/// tiap potongan — putus hanya bila data berhenti mengalir.

/// Respons [parts] potongan, satu tiap [gap].
MockClient _slow(int parts, Duration gap, {int status = 200}) =>
    MockClient.streaming((req, body) async {
      await body.drain<void>();
      final ctrl = StreamController<List<int>>();
      () async {
        for (var i = 0; i < parts; i++) {
          await Future<void>.delayed(gap);
          ctrl.add(utf8.encode(i == 0 ? '{"n":[' : '$i,'));
        }
        ctrl.add(utf8.encode('0]}'));
        await ctrl.close();
      }();
      return http.StreamedResponse(ctrl.stream, status);
    });

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const idle = Duration(milliseconds: 150);

  test('GET: body mengalir lebih lama dari timeout tetapi tak pernah diam → berhasil',
      () async {
    final api = ApiService.forTest(
        client: _slow(6, const Duration(milliseconds: 60)), idleTimeout: idle);
    final res = await api.get('/mobile/geodata/by-project/');
    expect(res.statusCode, 200);
    expect((jsonDecode(res.body) as Map)['n'], hasLength(6));
  });

  test('GET: body berhenti mengalir melewati timeout idle → error koneksi', () async {
    final api = ApiService.forTest(
        client: _slow(3, const Duration(milliseconds: 400)), idleTimeout: idle);
    await expectLater(
        api.get('/mobile/geodata/by-project/'),
        throwsA(isA<ApiException>()
            .having((e) => e.isConnectionError, 'isConnectionError', isTrue)));
  });

  test('POST: timeout hanya sampai header; respons besar yang mengalir tidak terputus',
      () async {
    final api = ApiService.forTest(
        client: _slow(6, const Duration(milliseconds: 60)), idleTimeout: idle);
    final res = await api.post('/mobile/geodata/',
        body: {'id': 'g1'}, timeout: const Duration(milliseconds: 200));
    expect(res.statusCode, 200);
    expect((jsonDecode(res.body) as Map)['n'], hasLength(6));
  });

  test('POST: header tak kunjung datang → timeout (error koneksi)', () async {
    final api = ApiService.forTest(
        client: MockClient((req) async {
          await Future<void>.delayed(const Duration(milliseconds: 400));
          return http.Response('{}', 200);
        }),
        idleTimeout: idle);
    await expectLater(
        api.post('/mobile/geodata/',
            body: {'id': 'g1'}, timeout: const Duration(milliseconds: 100)),
        throwsA(isA<ApiException>()
            .having((e) => e.isConnectionError, 'isConnectionError', isTrue)));
  });

  test('POST: header, body JSON & Content-Type tetap sama seperti sebelumnya',
      () async {
    late http.Request seen;
    final api = ApiService.forTest(client: MockClient((req) async {
      seen = req;
      return http.Response('{"ok":true}', 201);
    }));
    final res = await api.post('/mobile/geodata/', body: {'id': 'g1'});
    expect(res.statusCode, 201);
    expect(jsonDecode(seen.body), {'id': 'g1'});
    expect(seen.headers['Content-Type'] ?? seen.headers['content-type'],
        contains('application/json'));
  });
}
