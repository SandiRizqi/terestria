// Token AppTheme adalah getter yang ikut mode gelap (tasks/spec-locimap-port.md P3), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../utils/angles.dart';

/// Dial kompas (spec kompas, tasks/spec-locimap-port.md P1 K3): cincin derajat dan N/E/S/W berputar sehingga arah hadap HP
/// ada di atas; penanda arah hadap dan angka azimuth di tengah tetap.
class CompassDial extends StatefulWidget {
  const CompassDial({super.key, required this.azimuth, required this.label, this.target});

  /// Derajat; null = NA (dial diam di utara).
  final double? azimuth;

  /// Teks di bawah angka, mis. "True north".
  final String label;

  /// Azimuth ke tujuan (K4), dalam acuan yang sama dengan [azimuth]; null = tanpa jarum tujuan.
  final double? target;

  @override
  State<CompassDial> createState() => _CompassDialState();
}

class _CompassDialState extends State<CompassDial> {
  double _turned = 0;

  @override
  void initState() {
    super.initState();
    _turned = widget.azimuth ?? 0;
  }

  @override
  void didUpdateWidget(CompassDial old) {
    super.didUpdateWidget(old);
    final a = widget.azimuth;
    if (a != null) _turned = unwrapAngle(_turned, a);
  }

  @override
  Widget build(BuildContext context) {
    final azimuth = widget.azimuth;
    final text = azimuth == null ? 'NA' : '${azimuth.round() % 360}°';
    return Semantics(
      label: azimuth == null ? 'Azimuth not available' : 'Azimuth $text, ${widget.label}',
      excludeSemantics: true,
      // Dial utuh terlihat di tablet dan lanskap.
      child: Center(
        child: ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: math.min(420, MediaQuery.sizeOf(context).height * 0.6)),
        child: AspectRatio(
        aspectRatio: 1,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AnimatedRotation(
              turns: -_turned / 360,
              duration: const Duration(milliseconds: 150),
              child: CustomPaint(
                size: Size.infinite,
                painter: DialPainter(
                  ring: AppTheme.inputBackground,
                  face: AppTheme.cardBackground,
                  ink: AppTheme.textPrimary,
                  soft: AppTheme.textSecondary,
                  north: AppTheme.errorColor,
                ),
              ),
            ),
            if (widget.target != null && azimuth != null)
              AnimatedRotation(
                turns: (widget.target! - azimuth) / 360,
                duration: const Duration(milliseconds: 150),
                child: CustomPaint(
                    size: Size.infinite, painter: TargetNeedlePainter(color: AppTheme.warningColor)),
              ),
            CustomPaint(size: Size.infinite, painter: LubberPainter(color: AppTheme.primaryGreen)),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Azimuth', style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                Text(text,
                    style: TextStyle(
                        fontSize: 40,
                        fontWeight: FontWeight.w600,
                        color: azimuth == null ? AppTheme.textSecondary : AppTheme.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()])),
                Text(widget.label, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              ],
            ),
          ],
        ),
      ),
        ),
      ),
    );
  }
}

/// Cincin derajat: garis tiap 5°, garis tebal tiap 45° dengan angka, N/E/S/W di dalam.
class DialPainter extends CustomPainter {
  DialPainter({required this.ring, required this.face, required this.ink, required this.soft, required this.north});

  final Color ring, face, ink, soft, north;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = ring);
    canvas.drawCircle(c, r * 0.72, Paint()..color = face);
    final tick = Paint()..color = soft;
    for (var deg = 0; deg < 360; deg += 5) {
      final major = deg % 45 == 0;
      final a = (deg - 90) * math.pi / 180;
      final outer = r * 0.97, inner = r * (major ? 0.86 : 0.91);
      tick
        ..strokeWidth = major ? 2.5 : 1.2
        ..color = major ? ink : soft;
      canvas.drawLine(c + Offset(math.cos(a), math.sin(a)) * inner, c + Offset(math.cos(a), math.sin(a)) * outer, tick);
      if (major) _text(canvas, '$deg', c, r * 0.79, deg.toDouble(), TextStyle(fontSize: r * 0.085, color: ink, fontWeight: FontWeight.w600));
    }
    const letters = {'N': 0.0, 'E': 90.0, 'S': 180.0, 'W': 270.0};
    letters.forEach((l, deg) => _text(canvas, l, c, r * 0.55, deg,
        TextStyle(fontSize: r * 0.16, fontWeight: FontWeight.w800, color: l == 'N' ? north : ink)));
  }

  void _text(Canvas canvas, String s, Offset c, double radius, double deg, TextStyle style) {
    final tp = TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr)..layout();
    final a = (deg - 90) * math.pi / 180;
    canvas.save();
    canvas.translate(c.dx + math.cos(a) * radius, c.dy + math.sin(a) * radius);
    canvas.rotate(deg * math.pi / 180);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  @override
  bool shouldRepaint(DialPainter old) =>
      old.ring != ring || old.face != face || old.ink != ink || old.soft != soft || old.north != north;
}

/// Penanda arah hadap HP di atas dial (tetap).
class LubberPainter extends CustomPainter {
  LubberPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final top = c.dy - r;
    final path = Path()
      ..moveTo(c.dx, top + r * 0.02)
      ..lineTo(c.dx - r * 0.06, top - r * 0.08)
      ..lineTo(c.dx + r * 0.06, top - r * 0.08)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(LubberPainter old) => old.color != color;
}

/// Jarum tujuan (K4): menunjuk ke atas sebelum diputar sebesar azimuth relatif tujuan.
class TargetNeedlePainter extends CustomPainter {
  TargetNeedlePainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;
    final path = Path()
      ..moveTo(c.dx, c.dy - r * 0.70)
      ..lineTo(c.dx - r * 0.07, c.dy - r * 0.52)
      ..lineTo(c.dx + r * 0.07, c.dy - r * 0.52)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(TargetNeedlePainter old) => old.color != color;
}
