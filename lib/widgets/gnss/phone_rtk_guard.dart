import 'package:flutter/material.dart';

import '../../services/gps/phone_rtk_controller.dart';
import '../../services/tracking/tracking_session.dart';
import '../../services/tracking/tracking_session_manager.dart';
import '../../utils/ui_feedback.dart';
import '../common/modal_parts.dart';

/// Tanya dulu sebelum mesin Phone RTK dihentikan: titik yang sedang dirata-rata
/// ditolak, tracking yang merekam dari Phone RTK dikonfirmasi. true = lanjut.
Future<bool> confirmPhoneRtkStop(
  BuildContext context, {
  required bool capturing,
  required int recordingSessions,
  String title = 'Pause Phone RTK while tracking?',
  String content = 'Tracking is recording from Phone RTK. It gets no new '
      'points until Phone RTK is running again and has a good position.',
  String confirm = 'Continue',
  String keep = 'Keep tracking',
}) async {
  if (capturing) {
    showInfoFeedback(
        context, 'A point is being averaged. Wait until it is done.',
        warning: true);
    return false;
  }
  if (recordingSessions == 0) return true;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AppAlertDialog(
          title: Text(title),
          content: Text(content),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(confirm)),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, false), child: Text(keep)),
          ],
        ),
      ) ??
      false;
}

/// [confirmPhoneRtkStop] untuk aksi yang menjeda mesin yang sedang jalan
/// (uji/ganti/keluar akun, olah ulang rekaman).
Future<bool> mayInterruptPhoneRtk(BuildContext context) async {
  final rtk = PhoneRtkController.instance;
  if (!rtk.isRunning) return true;
  return confirmPhoneRtkStop(context,
      capturing: rtk.capturing,
      recordingSessions:
          TrackingSessionManager.instance.recordingFrom(TrackSource.rawGnss));
}
