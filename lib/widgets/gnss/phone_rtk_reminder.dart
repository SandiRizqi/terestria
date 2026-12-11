import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/location_service_v2.dart';
import '../../services/tracking/tracking_session_manager.dart';
import '../../utils/ui_feedback.dart';

/// Peringatan setelah layar peta ditutup: Phone RTK tidak dimatikan otomatis,
/// jadi user diberi tahu bahwa mesinnya masih memakai baterai.
void remindPhoneRtkStillOn(
  BuildContext context, {
  bool? running,
  bool? tracking,
  Future<void> Function()? onTurnOff,
}) {
  final location = LocationServiceV2();
  final on = running ?? location.phoneRtk.isRunning;
  final used =
      tracking ?? TrackingSessionManager.instance.recordingCount > 0;
  if (!on || used) return;
  showInfoFeedback(
    context,
    'Phone RTK is still on and uses battery.',
    warning: true,
    duration: const Duration(seconds: 8),
    action: SnackBarAction(
      label: 'Turn off',
      textColor: Colors.white,
      onPressed: () => unawaited(
          (onTurnOff ?? () => location.setPhoneRtkOn(false))()),
    ),
  );
}
