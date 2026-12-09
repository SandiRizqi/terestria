// Token AppTheme akan menjadi getter yang ikut mode gelap (tasks/todo-locimap-port.md D2), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';

import '../../services/compass/motion_source.dart';
import '../../services/compass/tilt.dart';
import '../../theme/app_theme.dart';
import 'compass_readouts.dart' show naText;

/// Clinometer (spec kompas, tasks/spec-locimap-port.md P1 K6): sudut sumbu panjang HP, persen lereng, dan gelembung.
class ClinometerView extends StatelessWidget {
  const ClinometerView({
    super.key,
    required this.gravity,
    required this.zeroOffset,
    required this.onSetZero,
    required this.onResetZero,
  });

  final Vec3? gravity;
  final double zeroOffset;
  final VoidCallback onSetZero, onResetZero;

  @override
  Widget build(BuildContext context) {
    final g = gravity;
    final tilt = g == null ? null : Tilt.fromGravity(g, zeroOffset: zeroOffset);
    final angle = tilt == null ? naText : '${tilt.angle.toStringAsFixed(1)}°';
    final pct = tilt?.percent;
    return Column(children: [
      const SizedBox(height: 8),
      Semantics(
        label: tilt == null ? 'Tilt not available' : 'Tilt ${tilt.angle.toStringAsFixed(1)} degrees',
        excludeSemantics: true,
        child: Text(angle,
            style: TextStyle(
                fontSize: 56,
                fontWeight: FontWeight.w600,
                color: tilt == null ? AppTheme.textSecondary : AppTheme.textPrimary,
                fontFeatures: const [FontFeature.tabularFigures()])),
      ),
      Text(pct == null ? 'Slope $naText' : 'Slope ${pct.toStringAsFixed(0)}%',
          style: TextStyle(fontSize: 18, color: AppTheme.textSecondary)),
      const SizedBox(height: 16),
      _Bubble(roll: tilt?.rollDeg, pitch: tilt?.angle),
      const SizedBox(height: 8),
      Text('Lay the long edge on the slope, or sight along it to the top of an object.',
          textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        TextButton(onPressed: g == null ? null : onSetZero, child: const Text('Set zero')),
        if (zeroOffset != 0) TextButton(onPressed: onResetZero, child: const Text('Reset zero')),
      ]),
    ]);
  }
}

/// Gelembung untuk HP yang diletakkan rata: di tengah = datar.
class _Bubble extends StatelessWidget {
  const _Bubble({this.roll, this.pitch});
  final double? roll, pitch;

  @override
  Widget build(BuildContext context) {
    const size = 140.0, bubble = 28.0;
    double off(double? deg) => ((deg ?? 0) / 30).clamp(-1.0, 1.0) * (size - bubble) / 2;
    final level = roll != null && pitch != null && roll!.abs() < 1 && pitch!.abs() < 1;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(alignment: Alignment.center, children: [
        Container(
          decoration: BoxDecoration(
              shape: BoxShape.circle, color: AppTheme.inputBackground, border: Border.all(color: AppTheme.borderColor, width: 2)),
        ),
        Container(
            width: bubble + 8,
            height: bubble + 8,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: AppTheme.textSecondary))),
        Transform.translate(
          // Gelembung naik ke sisi yang lebih tinggi.
          offset: Offset(-off(roll), off(pitch)),
          child: Container(
            width: bubble,
            height: bubble,
            decoration: BoxDecoration(shape: BoxShape.circle, color: level ? AppTheme.successColor : AppTheme.primaryGreen),
          ),
        ),
      ]),
    );
  }
}
