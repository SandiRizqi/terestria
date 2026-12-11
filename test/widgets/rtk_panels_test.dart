import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/screens/location/gnss_status_screen.dart';
import 'package:geoform_app/services/gps/gnss_status_model.dart';
import 'package:geoform_app/services/gps/ntrip_caster.dart';
import 'package:geoform_app/services/gps/ntrip_sourcetable.dart';
import 'package:geoform_app/services/gps/phone_rtk_controller.dart';
import 'package:geoform_app/services/gps/raw_gnss_service.dart';
import 'package:geoform_app/services/gps/rtk_solution.dart';
import 'package:geoform_app/services/location_service_v2.dart';
import 'package:geoform_app/widgets/collection/gps_status_banners.dart';
import 'package:geoform_app/widgets/gnss/rtk_panels.dart';

final now = DateTime.utc(2026, 12, 8, 3, 0, 0);

RtkSolution sol({int q = 1, String ntrip = 'streaming', List<RtcmMessage>? msgs, DateTime? t, double km = 12.3}) =>
    RtkSolution(
      time: t ?? now,
      q: q,
      lat: -6.123456789,
      lon: 106.987654321,
      h: 42.123,
      sdn: 0.01,
      sde: 0.012,
      sdu: 0.03,
      ns: 21,
      age: 1.2,
      ratio: 8.5,
      pdop: 1.4,
      hdop: 0.8,
      vdop: 1.1,
      gdop: 1.7,
      baselineKm: km,
      nbase: 14,
      base: const RtkBase('CJKT', -6.2, 106.85, 30),
      ntrip: NtripStatus(ntrip, 20480, ''),
      rtcmBps: 2400,
      rtcmMsgs: msgs ?? const [RtcmMessage(1077, 0.4), RtcmMessage(1019, 12), RtcmMessage(1005, 3)],
      baseSats: const {'G01', 'G02'},
    );

Widget host(Widget w) => MaterialApp(home: Scaffold(body: ListView(children: [w])));

void main() {
  test('utmFor: Jakarta di zona 48S', () {
    final u = utmFor(-6.2, 106.8);
    expect(u.label, '48S');
    expect(u.easting, closeTo(700000, 30000));
    expect(u.northing, closeTo(9314000, 20000));
  });

  test('FixRatio menghitung persentase FIX', () {
    final r = FixRatio()
      ..add(sol(q: 1))
      ..add(sol(q: 2))
      ..add(sol(q: 1))
      ..add(sol(q: 0)); // tanpa posisi: diabaikan
    expect(r.total, 3);
    expect(r.percent, closeTo(66.7, 0.1));
  });

  testWidgets('Solution panel: status, 8 desimal, UTM, σ, DOP, GPST', (t) async {
    await t.pumpWidget(host(RtkSolutionPanel(solution: sol(), fixPercent: 90)));
    expect(find.text('FIX'), findsOneWidget);
    expect(find.text('90 % FIX'), findsOneWidget);
    expect(find.text('-6.12345679'), findsOneWidget);
    expect(find.text('106.98765432'), findsOneWidget);
    expect(find.text('42.123 m'), findsOneWidget);
    expect(find.text('48S'), findsOneWidget);
    expect(find.text('1.7 / 1.4'), findsOneWidget);
    expect(find.text('03:00:00'), findsOneWidget); // UTC
    expect(find.text('03:00:18'), findsOneWidget); // GPST
  });

  testWidgets('Solution panel: tanpa posisi menyebut sebabnya', (t) async {
    RtkSolution s(int q) => RtkSolution.fromEvent(
        {'t': 0, 'q': q, 'diag': 'sats 30, range 0'})!;
    await t.pumpWidget(host(RtkSolutionPanel(solution: s(0))));
    expect(find.text('Why there is no position'), findsOneWidget);
    expect(find.text('sats 30, range 0'), findsOneWidget);
    await t.pumpWidget(host(RtkSolutionPanel(solution: s(4))));
    expect(find.text('sats 30, range 0'), findsNothing);
  });

  testWidgets('Corrections panel: NTRIP, base, RTCM, tanpa peringatan eph', (t) async {
    await t.pumpWidget(host(RtkCorrectionsPanel(solution: sol())));
    expect(find.text('STREAMING'), findsOneWidget);
    expect(find.text('CJKT'), findsOneWidget);
    expect(find.text('12.30 km'), findsOneWidget);
    expect(find.text('1077'), findsOneWidget);
    expect(find.textContaining('sends no ephemeris'), findsNothing);
  });

  testWidgets('Corrections panel: peringatan bila tanpa ephemeris RTCM', (t) async {
    Widget panel(int seconds) => host(RtkCorrectionsPanel(
        solution: sol(q: 0, msgs: const [RtcmMessage(1077, 0.4), RtcmMessage(1020, 1)]),
        streamingFor: Duration(seconds: seconds)));
    await t.pumpWidget(panel(20));
    expect(find.textContaining('ephemeris'), findsNothing);
    await t.pumpWidget(panel(120));
    expect(find.textContaining('(ephemeris)'), findsOneWidget);
  });

  group('phoneRtkBannersFor', () {
    PhoneRtkStatus running(RtkSolution s, {bool noCorr = false, MountpointChoice? mp}) =>
        PhoneRtkStatus(
            state: PhoneRtkState.running, last: s, noCorrections: noCorr, mountpoint: mp);

    test('FIX + streaming → tanpa banner', () {
      expect(phoneRtkBannersFor(running(sol()), required: FixQuality.fix, now: now),
          isEmpty);
    });
    test('belum masuk akun NTRIP → diminta Sign in', () {
      final b = phoneRtkBannersFor(const PhoneRtkStatus(needsAccount: true),
          required: FixQuality.corrected, now: now);
      expect(b.single.text, contains('Sign in'));
      expect(b.single.text, contains('Location Provider'));
    });
    test('jauh dari GPS HP → satu banner dengan jaraknya', () {
      final b = phoneRtkBannersFor(
          running(sol()).withSolution(sol(), now, phoneGap: 82.4),
          required: FixQuality.fix,
          now: now);
      expect(b.single.text, contains('82 m away'));
      expect(b.single.text, contains('Using phone GPS'));
    });
    test('GPS HP lebih akurat → disebut dengan kedua angkanya', () {
      final s = RtkSolution(
          time: now, q: 4, lat: -6, lon: 106, h: 0, sdn: 4, sde: 4,
          phone: const PhonePosition(-6, 106, 3.8),
          ntrip: const NtripStatus('streaming', 1, ''));
      final b = phoneRtkBannersFor(
          running(s).withSolution(s, now, phoneBetter: true),
          required: FixQuality.any,
          now: now);
      expect(b.single.text, contains('3.8 m'));
      expect(b.single.text, contains('5.7 m'));
      expect(b.single.text, contains('Using phone GPS'));
    });
    test('FLOAT saat syarat FIX → banner merah', () {
      final b = phoneRtkBannersFor(running(sol(q: 2)), required: FixQuality.fix, now: now);
      expect(b.single.text, contains('FLOAT'));
      expect(b.single.text, contains('not recorded'));
    });
    test('NTRIP putus dan base jauh', () {
      final b = phoneRtkBannersFor(
          running(sol(ntrip: 'connecting', km: 0), // belum ada base dari caster
              mp: const MountpointChoice(
                  NtripMountpoint(name: 'CPKU', lat: 0, lon: 0), 75, false, true)),
          required: FixQuality.any,
          now: now);
      expect(b.map((x) => x.text).join('|'), contains('waiting for corrections'));
      expect(b.map((x) => x.text).join('|'), contains('75 km'));
    });
    test('base nyata jauh (Nearest InaCORS) → peringatan jarak', () {
      RtkSolution far(double km) => RtkSolution(
          time: now, q: 2, lat: -0.5, lon: 117, h: 0, sdn: 0.3, sde: 0.3,
          baselineKm: km, ntrip: const NtripStatus('streaming', 1, ''));
      List<String> texts(double km) => [
            for (final b in phoneRtkBannersFor(
                running(far(km),
                    mp: MountpointChoice.at(NtripCasterProfile.inacorsNearest, -0.5, 117)),
                required: FixQuality.corrected,
                now: now))
              b.text
          ];
      expect(texts(12), isEmpty);
      expect(texts(48).single, contains('48 km'));
    });

    test('tanpa akun: sebabnya disebut walau belum ada posisi', () {
      final b = phoneRtkBannersFor(
          running(sol(q: 0, ntrip: 'off'), noCorr: true),
          required: FixQuality.corrected, now: now);
      expect(b.single.text, contains('NTRIP account'));
    });

    test('koreksi masuk, orbit belum lengkap: diminta menunggu, bukan ganti', () {
      PhoneRtkStatus st(int seconds) => PhoneRtkStatus(
          state: PhoneRtkState.running,
          streamingSince: now.subtract(Duration(seconds: seconds)),
          last: sol(q: 0, msgs: const [RtcmMessage(1077, 0.4)]));
      String text(int seconds) => phoneRtkBannersFor(st(seconds),
              required: FixQuality.corrected, now: now).single.text;
      expect(text(20), contains('orbit data'));
      expect(text(20), isNot(contains('choose another')));
      expect(text(100), contains('choose another'));
    });

    test('float belum cukup akurat → disebut batasnya', () {
      final b = phoneRtkBannersFor(
          running(RtkSolution(
              time: now, q: 2, lat: -6, lon: 106, h: 0, sdn: 3, sde: 3,
              ntrip: const NtripStatus('streaming', 1, ''))),
          required: FixQuality.corrected, now: now);
      expect(b.single.text, contains('4.2 m'));
      expect(b.single.text, contains('2 m or better'));
      expect(b.single.text, contains('set Required Fix Quality to Any'));
    });

    test('posisi basi → fallback GPS HP', () {
      final b = phoneRtkBannersFor(running(sol(t: now.subtract(const Duration(seconds: 9)))),
          required: FixQuality.any, now: now);
      expect(b.single.text, contains('9 s'));
    });
    test('error / off', () {
      expect(
          phoneRtkBannersFor(const PhoneRtkStatus(state: PhoneRtkState.error, message: 'boom'),
                  required: FixQuality.any, now: now)
              .single
              .text,
          contains('boom'));
      expect(phoneRtkBannersFor(const PhoneRtkStatus(), required: FixQuality.any, now: now),
          hasLength(1));
    });
  });

  testWidgets('GNSS Status: tab Solution memakai status Phone RTK', (t) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final status = ValueNotifier(const PhoneRtkStatus());
    final snaps = StreamController<GnssSnapshot>();
    addTearDown(snaps.close);
    await t.pumpWidget(MaterialApp(
      home: GnssStatusScreen(
        snapshots: snaps.stream,
        rtkStatus: status,
        onCheck: () async => throw const RawGnssException('X', 'x'),
      ),
    ));
    await t.tap(find.text('Solution'));
    await t.pumpAndSettle();
    expect(find.textContaining('No Phone RTK solution yet'), findsOneWidget);

    status.value = PhoneRtkStatus(state: PhoneRtkState.running, last: sol());
    await t.pump();
    expect(find.text('FIX'), findsOneWidget);
    expect(find.text('100 % FIX'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
