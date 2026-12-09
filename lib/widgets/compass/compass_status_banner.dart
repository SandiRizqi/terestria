// Token AppTheme akan menjadi getter yang ikut mode gelap (tasks/todo-locimap-port.md D2), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';

import '../../services/compass/compass_state.dart';
import '../../theme/app_theme.dart';

/// Peringatan di atas dial (spec kompas, tasks/spec-locimap-port.md P1 K3): kalibrasi, gangguan magnet, lokasi palsu.
/// HP tanpa kompas ditangani panel (dial diganti pemberitahuan).
class CompassStatusBanner extends StatelessWidget {
  const CompassStatusBanner({super.key, required this.status, required this.mockedLocation});

  final CompassStatus status;
  final bool mockedLocation;

  @override
  Widget build(BuildContext context) {
    final messages = <(IconData, String)>[
      if (status == CompassStatus.needsCalibration)
        (Icons.all_inclusive_rounded, 'Calibrate the compass: move the phone in a figure 8'),
      if (status == CompassStatus.interference)
        (Icons.electric_bolt_rounded, 'Magnetic interference: move away from metal, vehicles, and power lines'),
      if (mockedLocation) (Icons.location_off_outlined, 'Location is simulated'),
    ];
    if (messages.isEmpty) return const SizedBox.shrink();
    return Column(children: [
      for (final (icon, text) in messages)
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(color: AppTheme.warningSoft, borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Icon(icon, color: AppTheme.warningColor, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text,
                  style: TextStyle(color: AppTheme.warningColor, fontWeight: FontWeight.w600, fontSize: 14)),
            ),
          ]),
        ),
    ]);
  }
}
