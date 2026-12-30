import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../models/assignment.dart';
import '../../../models/basemap_model.dart';
import '../../../models/geo_data_model.dart';
import '../../../services/basemap/pdf_overlay_controller.dart';
import '../../../services/basemap_service.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/map_center.dart';
import '../../../widgets/map/basemap_layers.dart';
import '../../../widgets/map/map_attribution.dart';
import '../../../widgets/map/map_controls_column.dart';
import '../../../widgets/map/map_tool_button.dart';
import '../../../widgets/map/osm_tile_layer.dart';
import '../../data_collection/widgets/user_location_marker.dart';
import 'assignment_parts.dart';

/// Peta target dengan basemap yang sedang dipakai user.
class TargetMap extends StatefulWidget {
  const TargetMap(
      {super.key,
      required this.targets,
      required this.location,
      required this.onTap,
      this.loadBasemap});

  final List<AssignmentTarget> targets;
  final GeoPoint? location;
  final ValueChanged<AssignmentTarget> onTap;

  /// Untuk test; default [BasemapService.getSelectedBasemap].
  final Future<Basemap?> Function()? loadBasemap;

  @override
  State<TargetMap> createState() => _TargetMapState();
}

class _TargetMapState extends State<TargetMap> {
  /// Di atas jumlah ini, target digambar sebagai bulatan tanpa ikon sampai peta diperbesar.
  static const _maxIcons = 200;

  final _controller = MapController();
  late final _overlay = PdfOverlayController(onProblem: (_) {})..addListener(_rebuild);
  Basemap? _basemap;
  double _zoom = overviewZoom;
  LatLngBounds? _visible;
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _loadBasemap();
  }

  @override
  void didUpdateWidget(TargetMap old) {
    super.didUpdateWidget(old);
    // Target baru terunduh atau baru ditemukan pencarian: tunjukkan letaknya.
    if (!old.targets.any((t) => t.hasPosition) && _points.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && cameraOrNull(_controller) != null) _controller.fitCamera(_fit(_points));
      });
    }
  }

  @override
  void dispose() {
    _settle?.cancel();
    _controller.dispose();
    _overlay
      ..removeListener(_rebuild)
      ..dispose();
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  Future<void> _loadBasemap() async {
    final basemap = await (widget.loadBasemap ?? BasemapService().getSelectedBasemap)();
    if (!mounted) return;
    setState(() => _basemap = basemap);
    if (basemap != null) _overlay.show(basemap);
  }

  static LatLng _point(AssignmentTarget t) => LatLng(t.latitude!, t.longitude!);

  List<LatLng> get _points =>
      [for (final t in widget.targets) if (t.hasPosition) _point(t)];

  static CameraFit _fit(List<LatLng> points) => CameraFit.coordinates(
      coordinates: points, padding: const EdgeInsets.fromLTRB(40, 40, 72, 48), maxZoom: 17);

  /// Menunggu peta berhenti, supaya menggeser peta tetap ringan.
  void _moved(MapCamera camera) {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      setState(() {
        _zoom = camera.zoom;
        _visible = camera.visibleBounds;
      });
    });
  }

  List<Widget> _targetLayers() {
    final visible = _visible;
    final shown = [
      for (final t in widget.targets)
        if (t.hasPosition && (visible == null || visible.contains(_point(t)))) t,
    ];
    if (shown.length > _maxIcons) {
      return [
        CircleLayer(circles: [
          for (final t in shown)
            CircleMarker(
                point: _point(t),
                radius: 5,
                color: targetLook(t).color,
                borderColor: Colors.white,
                borderStrokeWidth: 1),
        ]),
      ];
    }
    final labels = _zoom >= 16;
    return [
      MarkerLayer(rotate: true, markers: [
        for (final t in shown)
          Marker(
            point: _point(t),
            width: 44,
            height: 44,
            child: Semantics(
              button: true,
              label: '${t.code}, ${targetLook(t).label}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => widget.onTap(t),
                child: Center(child: TargetDot(t)),
              ),
            ),
          ),
        if (labels)
          for (final t in shown)
            Marker(
              point: _point(t),
              width: 110,
              height: 20,
              alignment: const Alignment(0, 2.8),
              child: IgnorePointer(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(5)),
                    child: Text(t.code,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600)),
                  ),
                ),
              ),
            ),
      ]),
    ];
  }

  /// Ketukan pada bulatan kecil: target terdekat dalam jangkauan jari.
  void _tapped(LatLng at) {
    final camera = _controller.camera;
    final finger = camera.latLngToScreenPoint(at);
    AssignmentTarget? nearest;
    var best = 24.0;
    for (final t in widget.targets) {
      if (!t.hasPosition) continue;
      final p = camera.latLngToScreenPoint(_point(t));
      final d = math.sqrt(math.pow(p.x - finger.x, 2) + math.pow(p.y - finger.y, 2));
      if (d < best) {
        best = d;
        nearest = t;
      }
    }
    if (nearest != null) widget.onTap(nearest);
  }

  @override
  Widget build(BuildContext context) {
    final points = _points;
    final here = widget.location == null
        ? null
        : LatLng(widget.location!.latitude, widget.location!.longitude);
    final basemap = _basemap;
    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: here ?? indonesiaOverview,
            initialZoom: here == null ? overviewZoom : locationZoom,
            initialCameraFit: points.isEmpty ? null : _fit(points),
            onMapReady: () => _moved(_controller.camera),
            onPositionChanged: (camera, _) => _moved(camera),
            onTap: (_, at) => _tapped(at),
          ),
          children: [
            if (basemap == null)
              osmTileLayer()
            else
              ...buildBasemapLayers(basemap, overlay: _overlay.spec, fallback: osmTileLayer),
            ..._targetLayers(),
            if (here != null)
              MarkerLayer(markers: [
                Marker(
                    point: here,
                    width: 60,
                    height: 60,
                    child: const IgnorePointer(child: UserLocationMarker(bearing: 0))),
              ]),
          ],
        ),
        MapAttribution(basemap: basemap),
        MapControlsColumn(topInset: 260, children: [
          if (points.isNotEmpty)
            MapToolButton(
                icon: Icons.zoom_out_map_rounded,
                tooltip: 'Show all targets',
                onPressed: () => _controller.fitCamera(_fit(points))),
          MapToolButton(
              icon: Icons.my_location_rounded,
              tooltip: 'My location',
              iconColor: here == null ? AppTheme.borderColor : null,
              onPressed: here == null
                  ? null
                  : () => _controller.move(here, math.max(_controller.camera.zoom, locationZoom))),
        ]),
      ],
    );
  }
}
