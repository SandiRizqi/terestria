import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Label atribut layer di peta (peta koleksi data & peta notifikasi).
///
/// Lebar kotak mengikuti teks sampai [kLayerLabelMaxWidth]; teks yang lebih
/// panjang turun ke baris kedua dan baru dipotong "…" setelah baris kedua.
/// Label mengapung [kLayerLabelGap] di atas titiknya.

const double kLayerLabelMaxWidth = 160;
const double kLayerLabelMinWidth = 20;
const double kLayerLabelGap = 12;
const int _maxLines = 2;
const double _hPad = 4;
const double _vPad = 3;

// `inherit: false`: teks digambar PERSIS dengan gaya yang dipakai mengukur
// kotaknya (layerLabelLayout). Dulu teks mewarisi gaya tema (font Inter, lebih
// lebar dari font bawaan TextPainter) sehingga melebihi kotak: "123" turun ke
// baris kedua yang terpotong dan hanya "12" yang tampil.
const TextStyle _labelStyle = TextStyle(
  inherit: false,
  color: Colors.white,
  fontSize: 10,
  fontWeight: FontWeight.w600,
  height: 1.2,
);

/// Ukuran kotak label untuk [label] dan apakah teksnya terpotong.
({Size size, bool truncated}) layerLabelLayout(
  String label, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final painter = TextPainter(
    text: TextSpan(text: label, style: _labelStyle),
    textDirection: TextDirection.ltr,
    textAlign: TextAlign.center,
    textScaler: textScaler,
    maxLines: _maxLines,
    ellipsis: '…',
  )..layout(maxWidth: kLayerLabelMaxWidth - 2 * _hPad);
  final width = (painter.width + 2 * _hPad)
      .ceilToDouble()
      .clamp(kLayerLabelMinWidth, kLayerLabelMaxWidth);
  final height = (painter.height + 2 * _vPad).ceilToDouble();
  final truncated = painter.didExceedMaxLines;
  painter.dispose();
  return (size: Size(width, height), truncated: truncated);
}

/// Marker label: titik koordinat tepat di bawah-tengah widget, label di
/// atasnya dengan jarak [kLayerLabelGap].
Marker buildLayerLabelMarker(
  LatLng point,
  String label, {
  TextScaler textScaler = TextScaler.noScaling,
}) {
  final size = layerLabelLayout(label, textScaler: textScaler).size;
  return Marker(
    point: point,
    width: size.width,
    height: size.height + kLayerLabelGap,
    alignment: Alignment.bottomCenter,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: size.width,
          height: size.height,
          padding: const EdgeInsets.symmetric(
              horizontal: _hPad, vertical: _vPad),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(4),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: _labelStyle,
            textScaler: textScaler,
            textAlign: TextAlign.center,
            maxLines: _maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: kLayerLabelGap),
      ],
    ),
  );
}

/// Titik tempat label sebuah fitur GeoJSON ditaruh, sama di semua peta:
/// titik → titik itu; garis → titik tengah daftar koordinat; poligon →
/// rata-rata ring luar. Multi-geometri → satu titik per bagian.
/// Geometri rusak/tak dikenal → kosong (tanpa melempar).
List<LatLng> layerLabelAnchors(Map<String, dynamic> geometry) {
  LatLng pt(dynamic c) {
    final p = c as List<dynamic>;
    return LatLng((p[1] as num).toDouble(), (p[0] as num).toDouble());
  }

  LatLng? lineMid(dynamic line) {
    final pts = (line as List<dynamic>).map(pt).toList();
    return pts.length >= 2 ? pts[pts.length ~/ 2] : null;
  }

  LatLng? ringCentroid(dynamic polygon) {
    final rings = polygon as List<dynamic>;
    if (rings.isEmpty) return null;
    final outer = (rings[0] as List<dynamic>).map(pt).toList();
    if (outer.length < 3) return null;
    var lat = 0.0, lng = 0.0;
    for (final p in outer) {
      lat += p.latitude;
      lng += p.longitude;
    }
    return LatLng(lat / outer.length, lng / outer.length);
  }

  try {
    final coords = geometry['coordinates'];
    final anchors = switch (geometry['type']) {
      'Point' => <LatLng?>[pt(coords)],
      'MultiPoint' => (coords as List<dynamic>).map(pt).toList(),
      'LineString' => [lineMid(coords)],
      'MultiLineString' => (coords as List<dynamic>).map(lineMid).toList(),
      'Polygon' => [ringCentroid(coords)],
      'MultiPolygon' => (coords as List<dynamic>).map(ringCentroid).toList(),
      _ => const <LatLng?>[],
    };
    return anchors.whereType<LatLng>().toList();
  } catch (_) {
    return const [];
  }
}
