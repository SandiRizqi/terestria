import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../theme/app_theme.dart';

/// Warna & label bersama widget GNSS Status.

const Map<String, Color> constellationColor = {
  'GPS': Color(0xFF2563EB),
  'GLO': Color(0xFFDC2626),
  'GAL': Color(0xFF7C3AED),
  'BDS': Color(0xFFD97706),
  'QZS': Color(0xFF0D9488),
  'IRN': Color(0xFFDB2777),
  'SBS': Color(0xFF6B7280),
};

Color colorOfSystem(String sys) =>
    constellationColor[sys] ?? AppTheme.textSecondary;

/// Awalan RINEX: G05, R12, E24, C30, J02, I05, S27.
const Map<String, String> _rinexPrefix = {
  'GPS': 'G',
  'GLO': 'R',
  'GAL': 'E',
  'BDS': 'C',
  'QZS': 'J',
  'IRN': 'I',
  'SBS': 'S',
};

String satelliteLabel(GnssSatellite s) =>
    '${_rinexPrefix[s.sys] ?? '?'}${s.prn.toString().padLeft(2, '0')}';

Color colorOfCn0(double cn0) => switch (cn0Level(cn0)) {
      Cn0Level.weak => AppTheme.errorColor,
      Cn0Level.fair => AppTheme.warningColor,
      Cn0Level.strong => AppTheme.successColor,
    };

/// Elevation mask bawaan (derajat) — garis di skyplot; RTKLIB memakai nilai
/// yang sama di Fase 2.
const double defaultElevationMaskDeg = 15;

/// Lebar minimum (dp) untuk tata letak dua kolom (tablet / landscape).
const double gnssTwoColumnWidth = 600;

/// Kartu-kartu GNSS: satu kolom di HP portrait, dua kolom bila lebar
/// ≥ [gnssTwoColumnWidth]. Urutan dibagi bergantian kiri/kanan.
class ResponsiveCards extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const ResponsiveCards({super.key, required this.children, this.gap = 12});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      List<Widget> spaced(List<Widget> ws) => [
            for (var i = 0; i < ws.length; i++) ...[
              if (i > 0) SizedBox(height: gap),
              ws[i],
            ]
          ];
      if (c.maxWidth < gnssTwoColumnWidth || children.length < 2) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: spaced(children));
      }
      final left = [for (var i = 0; i < children.length; i += 2) children[i]];
      final right = [for (var i = 1; i < children.length; i += 2) children[i]];
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: spaced(left))),
          SizedBox(width: gap),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: spaced(right))),
        ],
      );
    });
  }
}
