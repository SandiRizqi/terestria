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

const TextStyle _labelStyle = TextStyle(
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
