import 'package:flutter/material.dart';

/// Petunjuk memulai navigasi, tampil selama belum ada tujuan. Tidak menghalangi gestur peta.
class NavigationHintChip extends StatelessWidget {
  const NavigationHintChip({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Text(
          'Press and hold the map to choose a destination',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: Colors.white),
        ),
      ),
    );
  }
}
