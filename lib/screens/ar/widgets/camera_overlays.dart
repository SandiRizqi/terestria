import 'package:flutter/material.dart';

import '../../../services/ar/ar_projection.dart';
import '../../../services/ar/ar_status.dart';
import '../../../theme/app_theme.dart';

/// Pesan di atas gambar kamera. Latarnya tegas supaya terbaca di atas gambar apa pun.
class ArStatusChip extends StatelessWidget {
  const ArStatusChip({super.key, required this.status});

  final ArStatus status;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: AppTheme.inkFill, borderRadius: BorderRadius.circular(12)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(
            switch (status.kind) {
              ArStatusKind.move => Icons.screen_rotation_alt_rounded,
              ArStatusKind.light => Icons.light_mode_outlined,
              ArStatusKind.gps => Icons.gps_not_fixed_rounded,
              ArStatusKind.compass => Icons.explore_outlined,
              ArStatusKind.route => Icons.alt_route_rounded,
              ArStatusKind.safety => Icons.directions_walk_rounded,
              ArStatusKind.battery => Icons.battery_alert_rounded,
            },
            size: 20,
            color: AppTheme.lightGreen,
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(status.text,
                style:
                    const TextStyle(color: AppTheme.textLight, fontSize: 14, height: 1.3, fontWeight: FontWeight.w600)),
          ),
        ]),
      ),
    );
  }
}

/// Panah di tepi layar: ke mana HP diputar supaya rute terlihat.
class TurnHintArrow extends StatelessWidget {
  const TurnHintArrow({super.key, required this.hint});

  final TurnHint hint;

  @override
  Widget build(BuildContext context) {
    final (icon, text) = switch (hint) {
      TurnHint.left => (Icons.arrow_back_rounded, 'Route is on your left'),
      TurnHint.right => (Icons.arrow_forward_rounded, 'Route is on your right'),
      _ => (Icons.u_turn_left_rounded, 'Turn around'),
    };
    return Align(
      alignment: switch (hint) {
        // Di bawah tengah supaya tidak menutupi peta kecil.
        TurnHint.left => const Alignment(-1, 0.6),
        TurnHint.right => const Alignment(1, 0.6),
        _ => const Alignment(0, 0.6),
      },
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Semantics(
          liveRegion: true,
          container: true,
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.all(12),
            constraints: const BoxConstraints(maxWidth: 132),
            decoration: BoxDecoration(color: AppTheme.inkFill, borderRadius: BorderRadius.circular(14)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 44, color: AppTheme.lightGreen),
              const SizedBox(height: 4),
              Text(text,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: AppTheme.textLight, fontSize: 14, height: 1.25, fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Tanda yang berdiri di atas belokan atau tujuan. Isinya sudah dibacakan oleh bar petunjuk.
class RouteSign extends StatelessWidget {
  const RouteSign({super.key, required this.icon, required this.label});

  static const size = Size(76, 96);

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.fromSize(
        size: size,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: AppTheme.primaryGreen,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: Icon(icon, size: 36, color: AppTheme.lightGreen),
            ),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: AppTheme.primaryGreen, borderRadius: BorderRadius.circular(8)),
              child: Text(label,
                  style: const TextStyle(color: AppTheme.textLight, fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ]),
        ),
      ),
    );
  }
}
