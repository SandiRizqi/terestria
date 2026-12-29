import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_compass/flutter_compass.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../models/route_result.dart';
import '../../services/ar/ar_frame.dart';
import '../../services/ar/ar_mesh.dart';
import '../../services/ar/ar_platform.dart';
import '../../services/ar/ar_projection.dart';
import '../../services/ar/ar_status.dart';
import '../../services/ar/camera_guide.dart';
import '../../services/ar/ar_alignment.dart' show groundDistance;
import '../../services/ar/record_scene.dart';
import '../../services/ar/route_scene.dart';
import '../../services/compass/wmm.dart';
import '../../services/navigation_progress.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../../widgets/ar/ar_view.dart';
import '../../widgets/common/modal_parts.dart' show sheetBorderRadius;
import '../navigation/widgets/instruction_bar.dart';
import '../navigation/widgets/route_style.dart' show cameraSideWidth, routeColor;
import 'camera_view_gate.dart' show CameraViewProblem;
import 'widgets/camera_inset_map.dart';
import 'widgets/camera_overlays.dart';
import 'widgets/field_labels.dart';

/// Data project untuk Camera view, dari halaman pengumpulan data.
class CameraFieldData {
  const CameraFieldData({required this.around, required this.revision, required this.open});

  final Future<List<FieldFeature>> Function(LatLng center) around;

  /// Objek baru berarti datanya berubah dan harus dimuat ulang.
  final Object Function() revision;

  /// Membuka detail record (`FieldFeature.source`).
  final Future<void> Function(Object source) open;
}

/// Kamera dengan peta kecil dan salah satu dari: garis rute di atas jalan beserta petunjuk belok, atau
/// data project di sekitar user bila [data] diisi (tasks/spec-ar-view.md (LociMap) §6). Layar pembukanya tetap
/// berjalan; layar ini hanya membaca [progress].
class CameraViewScreen extends StatefulWidget {
  const CameraViewScreen({super.key, required this.progress, this.data, this.useTexture, this.compass});

  final ValueNotifier<NavigationProgress> progress;
  final CameraFieldData? data;

  /// Hanya untuk test.
  final bool? useTexture;
  final Stream<CompassEvent>? compass;

  @override
  State<CameraViewScreen> createState() => _CameraViewScreenState();
}

class _CameraViewScreenState extends State<CameraViewScreen> with WidgetsBindingObserver {
  final _guide = CameraGuide();
  final _driving = DrivingGuard();

  /// Naik tiap frame kamera; hanya tanda di dunia nyata yang mengikutinya.
  final _tick = ValueNotifier(0);

  ArController? _ar;
  StreamSubscription<ArFrame>? _frames;
  StreamSubscription<CompassEvent>? _compassSub;
  Timer? _refresh;
  Object? _error;

  /// Naik saat user mencoba lagi: ArView baru berarti sesi kamera baru.
  int _attempt = 0;
  ArFrame? _frame;
  double? _compassAccuracy;
  double? _declination;
  ArPlacement? _placed;
  RoutePath? _drawnPath;
  double _drawnAt = 0;
  bool _drawnHidden = true;
  DateTime? _openedAt;
  bool _adjusting = false;
  bool _closing = false;

  /// Halaman lain menutupi layar ini (mis. ubah record): kamera dilepas sampai kembali.
  bool _covered = false;

  // Data project di sekitar user.
  List<FieldFeature>? _features;
  Nearby? _nearby;
  GroundPoint? _nearbyAt;
  List<LabelGroup> _labels = const [];
  List<Widget> _mapFeatures = const [];
  LatLng? _loadedAt;
  Object? _loadedRevision;
  bool _loading = false, _loadFailed = false, _sceneChanged = false;
  Size _viewSize = Size.zero;

  /// Pesan status di kiri atas; label tidak boleh berada di baliknya.
  final _chipKey = GlobalKey();
  double _chipBottom = 0;

  NavigationProgress get _progress => widget.progress.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.progress.addListener(_onProgress);
    _compassSub = (widget.compass ?? FlutterCompass.events)?.listen(_onCompass);
    _apply();
    // Bar, peta kecil, dan status cukup 5 kali per detik; kamera dan garis tidak menunggunya.
    _refresh = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (_covered) return;
      _refreshData();
      setState(() {});
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Halaman yang tertutup penuh oleh halaman lain dimatikan tickernya.
    // `valuesOf` baru ada sejak Flutter 3.35; `of` jalan juga di Flutter yang lebih lama.
    // ignore: deprecated_member_use
    final covered = !TickerMode.of(context);
    if (covered == _covered) return;
    _covered = covered;
    if (covered) _forgetSession();
  }

  /// Muat, pilih, dan kelompokkan data di sekitar posisi sekarang. Dipanggil 5 kali per detik; bagian yang
  /// berat hanya jalan bila user berpindah atau datanya berubah.
  void _refreshData() {
    final data = widget.data, local = _guide.local, position = _position;
    if (data == null || local == null || position == null || _covered) return;
    _chipBottom = switch (_chipKey.currentContext?.size) { final s? => 12 + s.height, null => 0 };
    final me = local.toLocal(position);
    final last = _loadedAt;
    if (!_loading &&
        (last == null ||
            !identical(data.revision(), _loadedRevision) ||
            groundDistance(local.toLocal(last), me) > 15)) {
      unawaited(_load(data, position));
    }
    final features = _features;
    if (features == null) return;
    if (_nearbyAt == null || groundDistance(_nearbyAt!, me) > 3) {
      final near = nearbyFeatures(features, local, me);
      _nearby = near;
      _nearbyAt = me;
      _sceneChanged = true;
      _mapFeatures = _insetLayers(near);
    }
    _labels = !_guide.placed || _viewSize.isEmpty
        ? const []
        : groupLabels(_nearby!.shown, _labelPlace, label: FieldLabel.sizeFor(MediaQuery.textScalerOf(context)));
  }

  Future<void> _load(CameraFieldData data, LatLng at) async {
    _loading = true;
    _loadedAt = at;
    _loadedRevision = data.revision();
    try {
      final found = await data.around(at);
      if (!mounted) return;
      _features = found;
      _nearbyAt = null;
      _loadFailed = false;
    } catch (e, st) {
      logError('Could not load nearby data', tag: 'CAMERA', error: e, stack: st);
      _loadFailed = true;
    } finally {
      _loading = false;
    }
  }

  List<Widget> _insetLayers(Nearby near) {
    final local = _guide.local!;
    return [
      PolylineLayer(polylines: [
        for (final f in near.shown)
          if (f.feature.shape != FieldShape.point)
            for (final part in f.parts)
              Polyline(points: [for (final p in part) local.toLatLng(p)], color: f.feature.color, strokeWidth: 3),
      ]),
      CircleLayer(circles: [
        for (final f in near.shown)
          if (f.feature.shape == FieldShape.point)
            for (final part in f.parts)
              CircleMarker(
                point: local.toLatLng(part.first),
                radius: 5,
                color: f.feature.color.withValues(alpha: 1),
                borderColor: Colors.white,
                borderStrokeWidth: 2,
              ),
      ]),
    ];
  }

  /// Ujung bawah label di layar; null bila objeknya di luar layar.
  Offset? _labelPlace(NearbyFeature f, GroundPoint at) {
    final p = _guide.groundToScreen(at, labelHeight(f.feature.shape), _viewSize);
    // HP rebah: panel di kiri menutupi sebagian gambar kamera.
    final left = cameraSideWidth(context) ?? 0.0;
    if (p == null || p.dx < left || p.dx > _viewSize.width || p.dy < 0 || p.dy > _viewSize.height) return null;
    return placeLabel(
      p,
      label: FieldLabel.sizeFor(MediaQuery.textScalerOf(context)),
      view: _viewSize,
      padding: MediaQuery.paddingOf(context).copyWith(left: left),
      top: _chipBottom,
      inset: _position == null ? null : _insetSize,
    );
  }

  Size get _insetSize =>
      cameraSideWidth(context) == null ? CameraInsetMap.portrait : CameraInsetMap.landscape;

  double _metersTo(NearbyFeature f) {
    final me = _guide.local!.toLocal(_position!);
    // Titik dihitung langsung; garis dan area memakai jarak saat dipilih (paling lama 3 m yang lalu).
    return f.feature.shape == FieldShape.point ? groundDistance(me, f.anchors.first) : f.distance;
  }

  Future<void> _openLabel(LabelGroup group) async {
    final source = group.members.length == 1
        ? group.lead.feature.source
        : await showFieldFeatureSheet(context, [for (final f in group.members) (f, _metersTo(f))]);
    if (source != null && mounted) await widget.data!.open(source);
  }

  LatLng? get _position {
    final gps = _progress.gps;
    return _guide.position ?? (gps == null ? null : LatLng(gps.latitude, gps.longitude));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.progress.removeListener(_onProgress);
    _frames?.cancel();
    _compassSub?.cancel();
    _refresh?.cancel();
    _tick.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _restartScene(away: true);
  }

  /// Ruang AR berganti: objek yang sedang tampil tidak lagi di tempatnya, jadi dihapus sampai letaknya
  /// diketahui lagi.
  void _restartScene({bool away = false}) {
    _guide.restart(away: away);
    _placed = null;
    _labels = const [];
    _drawnHidden = true;
    _sceneChanged = true;
    unawaited(_ar?.setMeshes(const <ArMesh>[]));
  }

  void _apply() {
    _guide.setRoute(_progress.route);
    final gps = _progress.gps;
    if (gps != null) {
      _guide.addGps(gps);
      _declination ??= Wmm.instance
          .at(gps.latitude, gps.longitude, decimalYear: decimalYear(DateTime.now()))
          .declination;
    }
  }

  void _onProgress() {
    if (!mounted) return;
    _apply();
    // Rute dihapus (mis. setelah tiba): tidak ada lagi yang ditampilkan.
    if (_progress.route == null && widget.data == null) return _close();
    final gps = _progress.gps;
    if (gps != null && _driving.add(gps.speed, gps.timestamp)) {
      _close('Camera view closed. It is for walking only.');
    }
  }

  void _close([String? message]) {
    if (_closing || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _closing = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context);
    if (message != null) messenger?.showSnackBar(SnackBar(content: Text(message)));
  }

  void _onCompass(CompassEvent e) {
    final h = e.headingForCameraMode;
    _compassAccuracy = e.accuracy;
    // Kedua platform memberi arah kamera terhadap utara magnetik.
    if (h != null) _guide.addHeading(h + (_declination ?? 0), e.accuracy);
  }

  void _onCreated(ArController c) {
    if (_covered) return;
    _ar = c;
    _frames = c.frames.listen(_onFrame, onError: _onError);
  }

  void _onError(Object e) {
    if (mounted) setState(() => _error = e);
  }

  /// Sesi kamera dilepas; ArView berikutnya membuka yang baru.
  void _forgetSession() {
    _frames?.cancel();
    _frames = null;
    _ar = null;
    _frame = null;
    _error = null;
    _restartScene();
  }

  void _onFrame(ArFrame f) {
    // Kamera jalan lagi, mis. setelah app lain melepasnya.
    if (_error != null) setState(() => _error = null);
    if (f.restarted) _restartScene();
    _frame = f;
    final place = _guide.update(f);
    if (place != null) {
      _openedAt ??= DateTime.now();
      widget.data == null ? _draw() : _drawData();
      _move(place);
    }
    _tick.value++;
  }

  void _draw() {
    final path = _guide.path, along = _guide.along;
    if (path == null || along == null || _progress.isCalculating) {
      if (!_drawnHidden) unawaited(_ar?.setMeshes(const <ArMesh>[]));
      _drawnHidden = true;
      return;
    }
    if (!_drawnHidden && identical(path, _drawnPath) && (along - _drawnAt).abs() < 3) return;
    _drawnHidden = false;
    _drawnPath = path;
    _drawnAt = along;
    unawaited(_ar?.setMeshes(buildRouteScene(path, along, color: routeColor)));
  }

  void _drawData() {
    final near = _nearby;
    if (near == null || !_sceneChanged) return;
    _sceneChanged = false;
    unawaited(_ar?.setMeshes(buildRecordScene(near.shown)));
  }

  void _move(ArPlacement p) {
    final last = _placed;
    if (last != null &&
        (p.yaw - last.yaw).abs() < 0.0002 &&
        (p.x - last.x).abs() + (p.y - last.y).abs() + (p.z - last.z).abs() < 0.003) {
      return;
    }
    _placed = p;
    unawaited(_ar?.setTransform(yaw: p.yaw, x: p.x, y: p.y, z: p.z));
  }

  void _turnLine(double degrees) {
    final now = _guide.alignment.offset;
    if (now != null) setState(() => _guide.alignment.manualOffset = now + degrees);
  }

  ArStatus? _status(DateTime now) {
    final gps = _progress.gps;
    final open = _openedAt == null ? Duration.zero : now.difference(_openedAt!);
    return arStatus(
      now: now,
      tracking: _frame?.tracking,
      issue: _frame?.issue,
      gpsAt: gps?.timestamp,
      gpsAccuracy: gps?.accuracy,
      headingKnown: _guide.heading != null || _guide.alignment.offset != null,
      compassAccuracy: _compassAccuracy,
      headingFromWalking: _guide.alignment.correctedByWalking || _guide.alignment.manualOffset != null,
      calculating: _progress.isCalculating,
      metersFromRoute: _guide.isOnRoute || _progress.isOffRoute ? null : _guide.distanceToRoute,
      justOpened: _openedAt != null && open < const Duration(seconds: 6),
      // Pengingat baterai: 15 detik, tiap 10 menit.
      openForLong: open.inMinutes >= 10 && open.inSeconds % 600 < 15,
    );
  }

  int get _segment {
    final along = _guide.along, path = _guide.path;
    if (along == null || path == null) return 0;
    final next = path.along.indexWhere((a) => a > along);
    return next <= 0 ? 0 : next - 1;
  }

  @override
  Widget build(BuildContext context) {
    final error = _error;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(fit: StackFit.expand, children: [
          if (!_covered) ArView(
                key: ValueKey(_attempt), onCreated: _onCreated, onError: _onError, useTexture: widget.useTexture),
          if (error == null) ...[
            if (_guide.ready) Positioned.fill(child: _signs()),
            if (widget.data != null) Positioned.fill(child: _fieldLabels()),
            if (_adjusting)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true, // tombol di panel melakukan hal yang sama
                onHorizontalDragUpdate: (d) => _turnLine(d.delta.dx * 0.1),
              ),
            _controls(context),
          ] else
            _errorPanel(error),
        ]),
      ),
    );
  }

  /// Tanda belokan (mulai 40 m) dan tujuan (mulai 60 m), menempel pada tempatnya di dunia nyata.
  Widget _signs() => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        return ValueListenableBuilder(
          valueListenable: _tick,
          builder: (context, _, __) {
            final next = _guide.nextStep, path = _guide.path;
            if (path == null || _progress.isCalculating) return const SizedBox.shrink();
            Widget? sign(double along, IconData icon, double meters) {
              final at = _guide.screenPoint(along, 0.1, size);
              if (at == null || at.dx < -40 || at.dx > size.width + 40) return null;
              return Positioned(
                left: at.dx - RouteSign.size.width / 2,
                top: at.dy - RouteSign.size.height,
                child: RouteSign(icon: icon, label: walkingDistance(meters)),
              );
            }

            final turning = next != null &&
                next.distance <= 40 &&
                next.step.sign != TurnSign.finish &&
                next.step.sign != TurnSign.continueOnStreet;
            return IgnorePointer(
              child: Stack(children: [
                if (_guide.remaining <= 60)
                  if (sign(path.length, Icons.flag_rounded, _guide.remaining) case final flag?) flag,
                if (turning)
                  if (sign(next.along, InstructionBar.signIcon(next.step.sign), next.distance) case final turn?) turn,
              ]),
            );
          },
        );
      });

  /// Label record, menempel pada tempatnya di dunia nyata.
  Widget _fieldLabels() => LayoutBuilder(builder: (context, box) {
        _viewSize = box.biggest;
        return ValueListenableBuilder(
          valueListenable: _tick,
          builder: (context, _, __) => Stack(children: [
            // Yang terdekat digambar paling atas.
            for (final g in _labels.reversed)
              if (_labelPlace(g.lead, g.anchor) case final at?)
                Positioned(
                  key: ValueKey(g.lead.feature.id),
                  left: at.dx,
                  top: at.dy,
                  child: FractionalTranslation(
                    translation: const Offset(-0.5, -1),
                    child: FieldLabel(
                      group: g,
                      meters: _metersTo(g.lead),
                      onTap: g.members.length == 1 && g.lead.feature.source == null ? null : () => _openLabel(g),
                    ),
                  ),
                ),
          ]),
        );
      });

  Widget _controls(BuildContext context) {
    final side = cameraSideWidth(context);
    final padding = MediaQuery.paddingOf(context);
    final next = _guide.nextStep;
    final status = _status(DateTime.now());
    final position = _position;
    final showBar = _progress.isOffRoute || next != null;

    final bar = Padding(
      padding: EdgeInsets.only(top: padding.top, left: side == null ? 0 : padding.left),
      child: InstructionBar(
        instruction: next?.step,
        distanceToNext: next?.distance ?? 0,
        following: next?.following,
        isOffRoute: _progress.isOffRoute,
        countdown: walkingDistance,
      ),
    );
    final chip = status == null ? null : ArStatusChip(key: _chipKey, status: status);
    final map = position == null
        ? null
        : SizedBox(
            width: _insetSize.width,
            height: _insetSize.height,
            child: CameraInsetMap(
              progress: _progress,
              position: position,
              heading: _guide.heading,
              segment: _segment,
              onTap: _close,
              features: _mapFeatures,
            ),
          );
    final hint = _guide.hint == TurnHint.none || _adjusting || !_guide.ready || _progress.isCalculating
        ? const SizedBox.shrink()
        : TurnHintArrow(hint: _guide.hint);

    final top = Padding(
      padding: const EdgeInsets.all(12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Align(alignment: Alignment.topLeft, child: chip)),
        if (map != null) ...[const SizedBox(width: 12), map],
      ]),
    );

    // Tanpa area gulir di atas kamera, supaya label di belakangnya tetap bisa diketuk.
    if (widget.data != null) {
      final overlay = Align(alignment: Alignment.topCenter, child: SafeArea(bottom: false, left: false, child: top));
      return side == null
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: overlay),
              _panel(padding, side: false),
            ])
          : Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              SizedBox(width: side, child: SingleChildScrollView(child: _panel(padding, side: true))),
              Expanded(child: overlay),
            ]);
    }
    if (side != null) {
      return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: side,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (showBar) bar else SizedBox(height: padding.top),
                  if (chip != null)
                    Padding(padding: EdgeInsets.fromLTRB(12 + padding.left, 12, 12, 12), child: chip),
                ]),
              ),
            ),
            _panel(padding, side: true),
          ]),
        ),
        Expanded(
          child: Stack(children: [
            hint,
            if (map != null) Positioned(top: padding.top + 12, right: padding.right + 12, child: map),
          ]),
        ),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        child: Stack(children: [
          hint,
          // Bisa digulir: dengan teks besar di HP kecil, isinya lebih tinggi dari layar.
          Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (showBar) bar else SizedBox(height: padding.top),
                top,
              ]),
            ),
          ),
        ]),
      ),
      _panel(padding, side: false),
    ]);
  }

  /// Judul dan keterangan panel.
  (String, String) _summary() {
    final accuracy = _progress.gps?.accuracy;
    final gps = accuracy == null ? 'No GPS position yet' : 'GPS accuracy ±${accuracy.round()} m';
    if (widget.data == null) {
      final m = _guide.remaining;
      return ('${m >= 1000 ? '${(m / 1000).toStringAsFixed(1)} km' : '${m.round()} m'} left', gps);
    }
    final near = _nearby;
    if (_loadFailed) return ('Could not load the data', 'It is tried again as you walk.');
    if (near == null) return (accuracy == null ? 'Waiting for GPS' : 'Loading nearby data', gps);
    if (near.total == 0) return ('Nothing within ${cameraRange.round()} m', 'Walk closer to your data.');
    return (
      '${near.total} ${near.total == 1 ? 'feature' : 'features'} nearby',
      near.total > near.shown.length ? 'Showing the nearest ${near.shown.length} of ${near.total}' : gps,
    );
  }

  Widget _panel(EdgeInsets padding, {required bool side}) {
    final (title, detail) = _summary();
    final data = widget.data != null;
    final placed = data ? _guide.placed : _guide.ready;
    final what = data ? 'markers' : 'line';
    final text = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
      Text(detail, style: TextStyle(fontSize: 14, color: AppTheme.textSecondary)),
    ]);
    final buttons = [
      _iconButton('Adjust position', Icons.tune_rounded,
          placed ? () => setState(() => _adjusting = true) : null),
      const SizedBox(width: 8),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: _close,
        child: const Text('Close'),
      ),
    ];
    return Container(
      key: const ValueKey('camera-view-panel'),
      decoration: BoxDecoration(
        color: AppTheme.cardBackground,
        borderRadius: sheetBorderRadius,
      ),
      padding: EdgeInsets.fromLTRB(20 + (side ? padding.left : 0), 14, 16, 14 + padding.bottom),
      child: _adjusting
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(
                      data
                          ? 'Match the markers to the ground.'
                          : 'Match the line to the road.',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
                ),
                const SizedBox(width: 8),
                TextButton(onPressed: () => setState(_guide.resetAdjustment), child: const Text('Reset')),
              ]),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                _iconButton('Turn $what left', Icons.rotate_left_rounded, () => _turnLine(-2)),
                _iconButton('Turn $what right', Icons.rotate_right_rounded, () => _turnLine(2)),
                _iconButton('Move $what left', Icons.west_rounded, () => _guide.shift(-1)),
                _iconButton('Move $what right', Icons.east_rounded, () => _guide.shift(1)),
                FilledButton(onPressed: () => setState(() => _adjusting = false), child: const Text('Done')),
              ]),
            ])
          // Dengan teks besar, tombolnya turun ke baris berikutnya.
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 10,
              children: [text, Row(mainAxisSize: MainAxisSize.min, children: buttons)],
            ),
    );
  }

  Widget _iconButton(String label, IconData icon, VoidCallback? onPressed) => IconButton.outlined(
        tooltip: label,
        onPressed: onPressed,
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        style: IconButton.styleFrom(
          foregroundColor: AppTheme.textPrimary,
          side: BorderSide(color: onPressed == null ? AppTheme.borderColor : AppTheme.textSecondary),
        ),
        icon: Icon(icon),
      );

  Widget _errorPanel(Object error) {
    final denied = error is PlatformException && error.code == 'cameraDenied';
    return Center(
      child: SingleChildScrollView(
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: AppTheme.cardBackground, borderRadius: BorderRadius.circular(20)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CameraViewProblem(
              title: denied ? 'Camera access is off' : 'Camera view stopped',
              detail: denied
                  ? 'Camera view draws on the camera image. Allow the camera to use it.'
                  : 'The camera could not keep running. Another app may be using it.',
              action: denied
                  ? ('Open settings', openAppSettings)
                  : (
                      'Try again',
                      () => setState(() {
                            _forgetSession();
                            _attempt++;
                          })
                    ),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: _close, child: const Text('Back to map')),
          ]),
        ),
      ),
    );
  }
}
