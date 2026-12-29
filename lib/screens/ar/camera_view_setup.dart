import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/ar/ar_platform.dart';
import '../../services/ar/ar_support.dart';
import '../../theme/app_theme.dart';

/// Memasang Google Play Services for AR selagi user masih online, supaya Camera view bisa dibuka di
/// lapangan tanpa internet (tasks/spec-ar-view.md (LociMap) §6).
mixin _CameraViewSetup<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _lifecycle;
  ArAvailability? availability;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    // Pemasangan terjadi di layar Google Play: hasilnya diketahui saat app kembali ke depan.
    _lifecycle = AppLifecycleListener(onResume: () => unawaited(refresh()));
    unawaited(refresh());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final a = await ArSupport.refresh();
    if (!mounted) return;
    setState(() => availability = a);
    if (_requested && a == ArAvailability.supported) {
      _requested = false;
      _say('Camera view is ready. It works without internet.');
    }
  }

  Future<void> install() async {
    _requested = true;
    try {
      if (await ArPlatform.requestInstall()) await refresh();
    } on PlatformException catch (e) {
      _requested = false;
      if (e.code == 'installDeclined') return;
      _say(e.code == 'unsupported'
          ? 'This phone does not support Camera view.'
          : 'Connect to the internet, then try again.');
    }
  }

  void _say(String text) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }
}

/// Tawaran di beranda. Tidak tampil bila HP sudah siap, tidak mendukung, atau user memilih "Not now".
class CameraViewSetupCard extends StatefulWidget {
  const CameraViewSetupCard({super.key});

  static const dismissedKey = 'camera_view_setup_dismissed';

  @override
  State<CameraViewSetupCard> createState() => _CameraViewSetupCardState();
}

class _CameraViewSetupCardState extends State<CameraViewSetupCard> with _CameraViewSetup {
  bool _dismissed = true;

  @override
  void initState() {
    super.initState();
    unawaited(SharedPreferences.getInstance().then((prefs) {
      if (mounted) setState(() => _dismissed = prefs.getBool(CameraViewSetupCard.dismissedKey) ?? false);
    }));
  }

  Future<void> _dismiss() async {
    setState(() => _dismissed = true);
    await (await SharedPreferences.getInstance()).setBool(CameraViewSetupCard.dismissedKey, true);
  }

  @override
  Widget build(BuildContext context) {
    if (_dismissed || availability != ArAvailability.needsInstall) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: AppTheme.cardBackground,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: AppTheme.borderColor),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Set up Camera view for the field',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
            const SizedBox(height: 4),
            Text(
              'It shows your route and data on the camera image. Install Google Play Services for AR now, '
              'while you have internet. After that it works offline.',
              style: TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              FilledButton(onPressed: install, child: const Text('Set up')),
              TextButton(onPressed: _dismiss, child: const Text('Not now')),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Baris di Settings: status, dan jalan untuk memasang kapan saja.
class CameraViewSetupRow extends StatefulWidget {
  const CameraViewSetupRow({super.key});

  @override
  State<CameraViewSetupRow> createState() => _CameraViewSetupRowState();
}

class _CameraViewSetupRowState extends State<CameraViewSetupRow> with _CameraViewSetup {
  @override
  Widget build(BuildContext context) {
    final (subtitle, onTap) = switch (availability) {
      null => ('Checking this phone', null),
      ArAvailability.supported => ('Ready. Works without internet.', null),
      ArAvailability.needsInstall => ('Install Google Play Services for AR once. Needs internet.', install),
      ArAvailability.unsupported => ('This phone does not support Camera view.', null),
      ArAvailability.unknown => ('Could not check this phone. Check your internet, then tap to try again.', refresh),
    };
    return ListTile(
      leading: Icon(Icons.view_in_ar_outlined, color: AppTheme.primaryText),
      title: Text(availability == ArAvailability.needsInstall ? 'Set up Camera view' : 'Camera view'),
      subtitle: Text(subtitle),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}
