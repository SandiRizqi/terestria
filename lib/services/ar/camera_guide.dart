import 'dart:math' as math;
import 'dart:ui';

import 'package:latlong2/latlong.dart';

import '../../models/geo_data_model.dart';
import '../../models/route_result.dart';
import '../../utils/angles.dart';
import '../../widgets/map/compass_button.dart' show shortestDelta;
import 'ar_alignment.dart';
import 'ar_frame.dart';
import 'ar_mesh.dart';
import 'ar_projection.dart';
import 'local_frame.dart';
import 'route_scene.dart';

/// Letak objek di ruang AR untuk `ArController.setTransform`.
typedef ArPlacement = ({double yaw, double x, double y, double z});

/// Menggabungkan rute, GPS, kompas, dan pose kamera menjadi apa yang digambar Camera view
/// (tasks/spec-ar-view.md (LociMap) §5). Tanpa widget, supaya bisa diuji dengan data tiruan.
class CameraGuide {
  /// Sejauh ini dari garis user masih dianggap berjalan di jalan itu.
  static const _onRouteMin = 8.0, _onRouteMax = 15.0;
  static const _smoothing = 0.05;

  /// Setelah app lama di latar, posisi baru ditunggu selama ini sebelum posisi lama dipakai.
  static const _gpsWait = Duration(seconds: 5), _shortAway = Duration(seconds: 10);

  CameraGuide({DateTime Function() now = DateTime.now}) : _now = now;
  final DateTime Function() _now;

  final alignment = ArAlignment();

  LocalFrame? _local;
  RouteResult? _route;
  RoutePath? _path;
  GeoPoint? _gps;
  ArFrame? _frame;
  double? _along;
  double _distanceToRoute = 0;
  double _lastArEast = 0, _lastArNorth = 0;

  /// Sejak kapan app di latar dan kapan kamera kembali; null setelah GPS mengirim posisi baru.
  DateTime? _awayAt, _backAt;

  // Yang sedang tampil; mendekati nilai terbaru sedikit demi sedikit supaya garis tidak melompat.
  GroundPoint? _shown;
  double _shownOffset = 0;
  double? _shownGround;

  /// Geseran dari user ("Adjust"): di rute selalu ke samping jalan (kanan positif), juga setelah belokan;
  /// tanpa rute, ke arah yang dipilih saat tombol ditekan.
  double _side = 0;
  GroundPoint _moved = const GroundPoint(0, 0);

  TurnHint _hint = TurnHint.none, _nextHint = TurnHint.none;
  int _hintFrames = 0;

  RoutePath? get path => _path;

  /// Jarak tempuh user di rute; null sebelum posisi diketahui.
  double? get along => _along;
  double get distanceToRoute => _distanceToRoute;
  double get remaining => _path == null ? 0 : _path!.length - (_along ?? 0);

  bool get isOnRoute => _distanceToRoute <= _routeLimit;
  double get _routeLimit => (_gps?.accuracy ?? _onRouteMin).clamp(_onRouteMin, _onRouteMax).toDouble();

  /// Posisi dan arah diketahui, jadi objek bisa ditaruh.
  bool get placed => _shown != null;

  /// Garis rute bisa ditaruh.
  bool get ready => placed && _path != null;

  /// Meter lokal yang dipakai semua objek; null sebelum fix pertama.
  LocalFrame? get local => _local;

  /// Arah hadap kamera dari utara sejati.
  double? get heading {
    final a = _frame?.cameraAzimuth;
    return a == null || _shown == null ? null : normalize360(a + _shownOffset);
  }

  /// Posisi user yang tampil (menempel ke jalan bila di jalur).
  LatLng? get position => _shown == null ? null : _local!.toLatLng(_shown!);

  TurnHint get hint => _hint;

  void setRoute(RouteResult? route) {
    if (identical(route, _route)) return;
    _route = route;
    _along = null;
    if (route == null || route.points.length < 2) {
      _path = null;
      return;
    }
    final points = route.latLngs;
    final local = _local ??= LocalFrame(points.first);
    _path = RoutePath([for (final p in points) local.toLocal(p)]);
    final gps = _gps;
    if (gps != null) _locate(local.toLocal(LatLng(gps.latitude, gps.longitude)));
  }

  /// Geser semua objek [meters] ke kanan layar (negatif: ke kiri).
  void shift(double meters) {
    final facing = heading;
    if (facing == null) return;
    if (_along != null && _path != null) {
      // Menghadap ke belakang: kanan layar adalah sisi kiri jalan.
      _side += shortestDelta(facing, _roadAzimuth).abs() <= 90 ? meters : -meters;
    } else {
      final d = rotateClockwise(GroundPoint(meters, 0), facing);
      _moved = GroundPoint(_moved.east + d.east, _moved.north + d.north);
    }
  }

  /// Kembali ke arah kompas dan posisi GPS.
  void resetAdjustment() {
    alignment.manualOffset = null;
    _side = 0;
    _moved = const GroundPoint(0, 0);
  }

  double get _roadAzimuth => groundAzimuth(_path!.pointAt(_along! - 1), _path!.pointAt(_along! + 1));
  GroundPoint get _shift =>
      _along == null || _path == null ? _moved : rotateClockwise(GroundPoint(_side, 0), _roadAzimuth);

  void addGps(GeoPoint gps) {
    if (identical(gps, _gps)) return;
    _gps = gps;
    if (_awayAt != null) {
      // Selama di latar user bisa berpindah jauh: posisi lama diganti, bukan dirata-rata.
      _awayAt = _backAt = null;
      alignment.forgetPosition();
    }
    _local ??= LocalFrame(LatLng(gps.latitude, gps.longitude));
    if (_tracking) {
      _addFix();
    } else {
      _locate(_gpsLocal);
    }
  }

  /// [trueHeading]: arah bagian belakang HP dari utara sejati.
  void addHeading(double trueHeading, double? accuracy) {
    final camera = _frame?.cameraAzimuth;
    if (!_tracking || camera == null) return;
    alignment.addCompass(trueHeading: trueHeading, cameraAzimuth: camera, accuracy: accuracy);
  }

  /// Ruang AR dimulai ulang. [away]: app masuk ke latar, jadi posisi terakhir mungkin sudah lewat.
  void restart({bool away = false}) {
    alignment.reset();
    if (away) {
      _awayAt = _now();
      _backAt = null;
    }
    _frame = null;
    _shown = null;
    _shownGround = null;
  }

  /// GPS hanya mengirim posisi baru bila user bergeser, jadi diam berarti posisi lama masih benar. Itu
  /// baru bisa disimpulkan setelah app beberapa detik kembali di depan.
  bool get _gpsUsable {
    final away = _awayAt;
    if (away == null) return _gps != null;
    final now = _now(), back = _backAt ??= now;
    return _gps != null && (back.difference(away) < _shortAway || now.difference(back) >= _gpsWait);
  }

  bool get _tracking => _frame?.tracking == ArTracking.normal;
  GroundPoint get _gpsLocal => _local!.toLocal(LatLng(_gps!.latitude, _gps!.longitude));
  void _addFix() => alignment.addFix(ar: _cameraPoint, gps: _gpsLocal, accuracy: _gps!.accuracy ?? 15);
  GroundPoint get _cameraPoint => GroundPoint(_frame!.cameraX, -_frame!.cameraZ);

  void _locate(GroundPoint p) {
    final n = _path?.nearest(p, near: _along);
    if (n == null) return;
    _along = n.along;
    _distanceToRoute = n.distance;
  }

  /// Letak objek untuk frame ini, atau null bila belum bisa ditaruh.
  ArPlacement? update(ArFrame frame) {
    _frame = frame;
    if (!_tracking) return null;
    final camera = _cameraPoint;
    if (alignment.positionAt(camera) == null && _gpsUsable) _addFix();
    final world = alignment.positionAt(camera), offset = alignment.offset;
    if (world == null || offset == null) return null;

    var target = world;
    final near = _path?.nearest(world, near: _along);
    if (near != null) {
      _along = near.along;
      _distanceToRoute = near.distance;
      // GPS meleset beberapa meter ke samping; di jalur, garis ditaruh di jalan yang diinjak user.
      if (isOnRoute) target = near.point;
    }
    // Objek ke kanan sama dengan user ke kiri.
    final shift = _shift;
    target = GroundPoint(target.east - shift.east, target.north - shift.north);

    final shown = _shown;
    if (shown == null || groundDistance(shown, target) > 25) {
      _shown = target;
      _shownOffset = offset;
    } else {
      final moved = rotateClockwise(GroundPoint(camera.east - _lastArEast, camera.north - _lastArNorth), _shownOffset);
      final e = shown.east + moved.east, n = shown.north + moved.north;
      _shown = GroundPoint(e + (target.east - e) * _smoothing, n + (target.north - n) * _smoothing);
      _shownOffset = _shownOffset + shortestDelta(_shownOffset, offset) * (alignment.manualOffset == null ? _smoothing : 0.3);
    }
    _lastArEast = camera.east;
    _lastArNorth = camera.north;

    final ground = frame.groundY ?? frame.cameraY - 1.5;
    _shownGround = _shownGround == null ? ground : _shownGround! + (ground - _shownGround!) * _smoothing;
    _updateHint();

    final origin = _toAr(const GroundPoint(0, 0));
    return (yaw: _shownOffset * math.pi / 180, x: origin.east, y: _shownGround!, z: -origin.north);
  }

  GroundPoint _toAr(GroundPoint world) {
    final camera = _cameraPoint, shown = _shown!;
    final d = rotateClockwise(GroundPoint(world.east - shown.east, world.north - shown.north), -_shownOffset);
    return GroundPoint(camera.east + d.east, camera.north + d.north);
  }

  /// Posisi layar untuk titik rute setinggi [height] meter dari tanah; null bila di belakang kamera.
  Offset? screenPoint(double along, double height, Size size) {
    final path = _path;
    return path == null ? null : groundToScreen(path.pointAt(along), height, size);
  }

  /// Sama, untuk titik mana pun di tanah.
  Offset? groundToScreen(GroundPoint at, double height, Size size) {
    final frame = _frame;
    if (frame == null || !placed || _shownGround == null) return null;
    final p = _toAr(at);
    return projectToScreen(p.east, _shownGround! + height, -p.north,
        view: frame.view, projection: frame.projection, size: size);
  }

  /// Ada bagian garis di layar, di luar tepi yang ditutup kartu belok dan panel.
  bool get _lineVisible {
    for (var d = 1.0; d <= 40; d += 3) {
      final p = screenPoint(_along! + d, 0, const Size(1, 1));
      if (p != null && p.dx > 0.03 && p.dx < 0.97 && p.dy > 0.12 && p.dy < 0.82) return true;
    }
    return false;
  }

  void _updateHint() {
    var next = TurnHint.none;
    final heading = this.heading;
    if (ready && heading != null && _along != null && (remaining > 5 || !isOnRoute) && !_lineVisible) {
      final goal = _path!.pointAt(isOnRoute ? _along! + 10 : _along!);
      next = turnHint(
        heading: heading,
        target: groundAzimuth(_shown!, goal),
        halfView: halfFieldOfView(_frame!.projection),
      );
    }
    // Harus bertahan sebentar supaya tidak berkedip di batas layar.
    _hintFrames = next == _nextHint ? _hintFrames + 1 : 0;
    _nextHint = next;
    if (_hintFrames >= 10) _hint = next;
  }

  /// Manuver berikutnya, jaraknya di sepanjang rute, dan manuver sesudahnya.
  ({RouteInstruction step, double distance, double along, RouteInstruction? following})? get nextStep {
    final route = _route, path = _path, at = _along;
    if (route == null || path == null || at == null || route.instructions.isEmpty) return null;
    double place(RouteInstruction i) => path.along[i.interval.clamp(0, path.along.length - 1)];
    final steps = route.instructions;
    var i = steps.indexWhere((s) => place(s) > at + 2);
    if (i < 0) i = steps.length - 1;
    final d = place(steps[i]);
    return (
      step: steps[i],
      distance: math.max(0, d - at),
      along: d,
      following: i + 1 < steps.length ? steps[i + 1] : null,
    );
  }
}
