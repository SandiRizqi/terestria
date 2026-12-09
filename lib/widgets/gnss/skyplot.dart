import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../theme/app_theme.dart';
import 'gnss_style.dart';

/// Skyplot polar: pusat = zenit, lingkar luar = horizon, utara di atas.
/// Satelit dipakai = lingkaran berisi; tidak dipakai = cincin kosong.
class Skyplot extends StatelessWidget {
  final List<GnssSatellite> satellites;
  final double elevationMaskDeg;

  const Skyplot({
    super.key,
    required this.satellites,
    this.elevationMaskDeg = defaultElevationMaskDeg,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: Semantics(
        label: 'Skyplot with ${satellites.length} satellites',
        child: CustomPaint(
          painter: _SkyplotPainter(satellites, elevationMaskDeg),
        ),
      ),
    );
  }
}

class _SkyplotPainter extends CustomPainter {
  final List<GnssSatellite> satellites;
  final double maskDeg;
  _SkyplotPainter(this.satellites, this.maskDeg);

  @override
  void paint(Canvas canvas, Size size) {
    const labelPad = 18.0;
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - labelPad;
    if (r <= 0) return;

    final grid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = AppTheme.borderColor;
    for (final el in [0, 30, 60]) {
      canvas.drawCircle(c, r * (90 - el) / 90, grid);
    }
    canvas.drawLine(c.translate(-r, 0), c.translate(r, 0), grid);
    canvas.drawLine(c.translate(0, -r), c.translate(0, r), grid);

    // Elevation mask
    canvas.drawCircle(
        c,
        r * (90 - maskDeg) / 90,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = AppTheme.warningColor.withValues(alpha: 0.7));

    void text(String s, Offset at, {Color? color, double size = 11, bool bold = false}) {
      final tp = TextPainter(
        text: TextSpan(
            text: s,
            style: TextStyle(
                fontSize: size,
                color: color ?? AppTheme.textSecondary,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }

    text('N', c.translate(0, -r - 10), bold: true);
    text('S', c.translate(0, r + 10), bold: true);
    text('E', c.translate(r + 10, 0), bold: true);
    text('W', c.translate(-r - 10, 0), bold: true);
    text('30°', c.translate(4, -r * 60 / 90 + 8), size: 9);
    text('60°', c.translate(4, -r * 30 / 90 + 8), size: 9);

    for (final s in satellites) {
      final p = c + skyplotOffset(s.az, s.el, r);
      final color = colorOfSystem(s.sys);
      if (s.used) {
        canvas.drawCircle(p, 11, Paint()..color = color);
      } else {
        canvas.drawCircle(p, 11, Paint()..color = Colors.white);
        canvas.drawCircle(
            p,
            11,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = color);
      }
      text(s.prn.toString(), p,
          color: s.used ? Colors.white : color, size: 10, bold: true);
    }
  }

  @override
  bool shouldRepaint(_SkyplotPainter old) =>
      old.satellites != satellites || old.maskDeg != maskDeg;
}
