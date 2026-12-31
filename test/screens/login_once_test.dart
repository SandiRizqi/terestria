import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/auth/login_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Silent implements HttpClient {
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => Completer<HttpClientRequest>().future;
  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets('Done ditekan dua kali: login hanya dikirim sekali', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var requests = 0;
    await HttpOverrides.runZoned(() async {
      await tester.pumpWidget(const MaterialApp(home: LoginScreen()));
      await tester.enterText(find.byType(TextFormField).at(0), 'andi');
      await tester.enterText(find.byType(TextFormField).at(1), 'contoh123');
      for (var i = 0; i < 2; i++) {
        // Fokus lagi: Done menutup keyboard.
        await tester.showKeyboard(find.byType(TextFormField).at(1));
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
      }
      expect(requests, 1);
    }, createHttpClient: (_) {
      requests++;
      return _Silent();
    });
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 3));
  });
}
