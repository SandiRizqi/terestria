import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

import '../models/basemap_model.dart';
import '../models/geo_data_model.dart';
import '../models/route_result.dart';
import 'basemap/pdf_overlay.dart';

/// Keadaan layar Navigation yang juga dipakai Camera view. Perbandingannya per objek: rute dan posisi
/// selalu objek baru saat berubah.
@immutable
class NavigationProgress {
  const NavigationProgress({
    this.gps,
    this.route,
    this.destination,
    this.isNavigating = false,
    this.isCalculating = false,
    this.isOffRoute = false,
    this.basemap,
    this.overlay,
  });

  final GeoPoint? gps;
  final RouteResult? route;
  final LatLng? destination;
  final bool isNavigating, isCalculating, isOffRoute;
  final Basemap? basemap;
  final PdfOverlaySpec? overlay;

  @override
  bool operator ==(Object other) =>
      other is NavigationProgress &&
      identical(gps, other.gps) &&
      identical(route, other.route) &&
      destination == other.destination &&
      isNavigating == other.isNavigating &&
      isCalculating == other.isCalculating &&
      isOffRoute == other.isOffRoute &&
      identical(basemap, other.basemap) &&
      identical(overlay, other.overlay);

  @override
  int get hashCode => Object.hash(gps, route, destination, isNavigating, isCalculating, isOffRoute, basemap, overlay);
}
