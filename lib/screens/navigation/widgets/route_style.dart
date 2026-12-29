import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../theme/app_theme.dart';

/// Warna garis rute di peta dan di Camera view.
final Color routeColor = Colors.blue.shade600;

/// Garis rute: sisa rute biru, bagian yang sudah dilewati abu-abu, keluar rute putus-putus.
List<Polyline> routePolylines({
  required List<LatLng> points,
  required bool isNavigating,
  required int currentSegment,
  required bool isOffRoute,
}) {
  final pattern =
      isOffRoute ? StrokePattern.dashed(segments: const [12, 8]) : const StrokePattern.solid();
  if (isNavigating && currentSegment > 0 && currentSegment < points.length) {
    return [
      Polyline(
        points: points.sublist(0, currentSegment + 1),
        color: AppTheme.textSecondary,
        strokeWidth: 5,
      ),
      Polyline(
        points: points.sublist(currentSegment),
        color: routeColor,
        strokeWidth: 6,
        pattern: pattern,
      ),
    ];
  }
  return [
    Polyline(
      points: points,
      color: isOffRoute ? Colors.orange : routeColor,
      strokeWidth: 6,
      pattern: pattern,
    ),
  ];
}

/// Penanda tujuan rute.
class RouteDestinationPin extends StatelessWidget {
  const RouteDestinationPin({super.key});

  @override
  Widget build(BuildContext context) =>
      const Icon(Icons.location_on_rounded, color: Colors.red, size: 36);
}

/// Lebar kolom kiri Camera view saat HP dimiringkan; null di posisi tegak. Di bawah separuh layar
/// supaya bidikan tengah tetap terlihat.
double? cameraSideWidth(BuildContext context) {
  final size = MediaQuery.sizeOf(context);
  return size.height < 500 ? math.min(380, size.width * 0.45) : null;
}
