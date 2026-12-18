import 'package:flutter/material.dart';

/// Tinggi tepi bawah tombol timbul.
const double raisedEdge = 3;

/// Gelapkan sisi bawah [shape] setebal [edge], seperti sisi tombol fisik. Warnanya hitam tembus
/// pandang, jadi mengikuti warna tombol (hijau jadi hijau tua, merah jadi merah tua).
void _paintEdge(Canvas canvas, RRect shape, double edge, double strength) {
  if (edge <= 0) return;
  canvas.drawPath(
    Path.combine(
      PathOperation.difference,
      Path()..addRRect(shape),
      Path()..addRRect(shape.shift(Offset(0, -edge))),
    ),
    Paint()..color = Colors.black.withValues(alpha: strength),
  );
}

/// Bentuk tombol timbul untuk [Material], FAB, dan `ShapeDecoration`: sudut membulat tanpa garis
/// tepi, dengan sisi bawah lebih gelap. Radius besar menghasilkan lingkaran.
class RaisedBorder extends RoundedRectangleBorder {
  final double radius;

  /// Kepekatan sisi bawah; kecilkan untuk tombol putih supaya tidak tampak kotor.
  final double strength;

  RaisedBorder(this.radius, {this.strength = 0.22})
      : super(borderRadius: BorderRadius.circular(radius));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) => _paintEdge(
      canvas,
      RRect.fromRectAndRadius(rect, Radius.circular(radius)).scaleRadii(),
      raisedEdge,
      strength);

  // Tanpa ini animasi Material menggantinya dengan RoundedRectangleBorder biasa.
  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => this;
  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => null;

  @override
  bool operator ==(Object other) =>
      other is RaisedBorder && other.radius == radius && other.strength == strength;
  @override
  int get hashCode => Object.hash(radius, strength);
}

class _EdgePainter extends CustomPainter {
  final double edge;
  const _EdgePainter(this.edge);

  @override
  void paint(Canvas canvas, Size size) => _paintEdge(canvas,
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)).scaleRadii(), edge, 0.22);

  @override
  bool shouldRepaint(_EdgePainter old) => old.edge != edge;
}

/// Efek timbul tombol isian (Elevated/Filled) dari tema: bayangan lembut dan sisi bawah lebih
/// gelap; saat ditekan tombol turun, saat nonaktif rata. Berlaku untuk warna latar apa pun.
ButtonStyle raisedButtonStyle(ButtonStyle base) => base.copyWith(
      shadowColor: WidgetStatePropertyAll(Colors.black.withValues(alpha: 0.45)),
      elevation: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.disabled)
          ? 0
          : s.contains(WidgetState.pressed)
              ? 1
              : 3),
      backgroundBuilder: (context, states, child) => CustomPaint(
        painter: _EdgePainter(states.contains(WidgetState.disabled)
            ? 0
            : states.contains(WidgetState.pressed)
                ? 1
                : raisedEdge),
        child: child,
      ),
    );
