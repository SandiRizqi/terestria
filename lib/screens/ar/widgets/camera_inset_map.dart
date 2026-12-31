import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../services/navigation_progress.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/map/basemap_layers.dart';
import '../../../widgets/map/map_attribution.dart';
import '../../../widgets/map/osm_tile_layer.dart';
import '../../data_collection/widgets/user_location_marker.dart';
import '../../navigation/widgets/route_style.dart';

/// Peta kecil di kanan atas Camera view: posisi, arah hadap kamera, dan rute. Utara di atas, sama
/// seperti peta Navigation. Ketuk untuk kembali ke peta penuh.
class CameraInsetMap extends StatefulWidget {
  const CameraInsetMap({
    super.key,
    required this.progress,
    required this.position,
    required this.heading,
    required this.segment,
    required this.onTap,
    this.features = const [],
  });

  /// Ukuran di HP tegak dan rebah. `cameraRange` mencapai sudutnya pada [zoom].
  static const portrait = Size(136, 156), landscape = Size(150, 130);
  static const zoom = 17.0;

  final NavigationProgress progress;
  final LatLng position;
  final double? heading;

  /// Ruas rute tempat user berada; bagian sebelumnya digambar pudar.
  final int segment;
  final VoidCallback onTap;

  /// Layer data di sekitar user (Camera view dari halaman pengumpulan data).
  final List<Widget> features;

  @override
  State<CameraInsetMap> createState() => _CameraInsetMapState();
}

class _CameraInsetMapState extends State<CameraInsetMap> {
  final _map = MapController();
  bool _ready = false;

  @override
  void didUpdateWidget(CameraInsetMap old) {
    super.didUpdateWidget(old);
    if (_ready && old.position != widget.position) _map.move(widget.position, _map.camera.zoom);
  }

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.progress;
    final basemap = p.basemap;
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      label: 'Map with your position and ${widget.progress.route == null ? 'nearby data' : 'route'}. Opens the full map',
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.cardBackground,
          borderRadius: radius,
          border: Border.all(color: Colors.white, width: 2),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(fit: StackFit.expand, children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: widget.position,
              initialZoom: CameraInsetMap.zoom,
              backgroundColor: AppTheme.inputBackground,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.none),
              onMapReady: () => _ready = true,
            ),
            children: [
              if (basemap != null)
                ...buildBasemapLayers(basemap, overlay: p.overlay, fallback: onlineOsmLayer)
              else
                onlineOsmLayer(),
              if (p.route != null)
                PolylineLayer(
                  polylines: routePolylines(
                    points: p.route!.latLngs,
                    isNavigating: true,
                    currentSegment: widget.segment,
                    isOffRoute: p.isOffRoute,
                  ),
                ),
              ...widget.features,
              MarkerLayer(markers: [
                if (p.destination != null)
                  Marker(point: p.destination!, width: 40, height: 40, child: const RouteDestinationPin()),
                Marker(
                  point: widget.position,
                  width: 60,
                  height: 60,
                  child: UserLocationMarker(bearing: widget.heading ?? 0),
                ),
              ]),
            ],
          ),
          // Tautannya ada di peta penuh, yang terbuka saat peta ini diketuk.
          MapAttribution(basemap: basemap, right: 4),
          Positioned(
            top: 6,
            right: 6,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: AppTheme.inkFill, borderRadius: BorderRadius.circular(8)),
              child: const Icon(Icons.open_in_full_rounded, size: 14, color: AppTheme.textLight),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: InkWell(borderRadius: radius, onTap: widget.onTap),
          ),
        ]),
      ),
    );
  }
}
