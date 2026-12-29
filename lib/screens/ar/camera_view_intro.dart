import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Penjelasan sebelum Camera view dipakai pertama kali (tasks/spec-ar-view.md (LociMap) §6).
class CameraViewIntro extends StatelessWidget {
  const CameraViewIntro({super.key, required this.onContinue});

  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    Widget point(IconData icon, String title, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 26, color: AppTheme.primaryColor),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
                const SizedBox(height: 2),
                Text(text, style: TextStyle(fontSize: 15, height: 1.4, color: AppTheme.textSecondary)),
              ]),
            ),
          ]),
        );
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(
        header: true,
        child: Text('See your map on the camera',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
      ),
      const SizedBox(height: 20),
      point(Icons.directions_walk_rounded, 'Look around while walking',
          'Watch the ground and traffic, not only the screen. Camera view closes when you drive.'),
      point(Icons.gps_fixed_rounded, 'Positions are approximate',
          'GPS and the compass can be off by several metres. Do not use it to decide a boundary.'),
      point(Icons.photo_camera_outlined, 'The camera image stays on your phone', 'Terestria does not save it or send it.'),
      const SizedBox(height: 4),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: onContinue,
        child: const Text('Open camera'),
      ),
    ]);
  }
}
