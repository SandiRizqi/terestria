import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/ar/ar_platform.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import 'camera_view_intro.dart';

enum _Problem { unsupported, cameraDenied, needsInstall, offline, failed }

/// Penjelasan pertama, dukungan HP, izin kamera, dan ARCore, lalu membuka [builder].
class CameraViewGate extends StatefulWidget {
  const CameraViewGate({super.key, required this.builder});

  final WidgetBuilder builder;

  static const introKey = 'camera_view_intro_seen';

  @override
  State<CameraViewGate> createState() => _CameraViewGateState();
}

class _CameraViewGateState extends State<CameraViewGate> {
  _Problem? _problem;
  bool _ready = false;
  bool _intro = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    if (prefs.getBool(CameraViewGate.introKey) ?? false) return _check();
    setState(() => _intro = true);
  }

  Future<void> _continue() async {
    setState(() => _intro = false);
    await (await SharedPreferences.getInstance()).setBool(CameraViewGate.introKey, true);
    await _check();
  }

  Future<void> _check() async {
    if (_problem != null) setState(() => _problem = null);
    try {
      if (await ArPlatform.availability() == ArAvailability.unsupported) return _show(_Problem.unsupported);
      // iPhone: ARKit meminta izin kamera sendiri.
      if (ArPlatform.usesTexture && !await Permission.camera.request().isGranted) {
        return _show(_Problem.cameraDenied);
      }
      if (ArPlatform.usesTexture && !await ArPlatform.requestInstall()) return _show(_Problem.needsInstall);
      await Permission.locationWhenInUse.request(); // kompas utara sejati di iPhone
      if (mounted) setState(() => _ready = true);
    } on PlatformException catch (e) {
      _show(switch (e.code) {
        'installFailed' => _Problem.offline,
        'installDeclined' => _Problem.needsInstall,
        'unsupported' => _Problem.unsupported,
        _ => _Problem.failed,
      });
    }
  }

  void _show(_Problem p) {
    if (mounted) setState(() => _problem = p);
  }

  @override
  Widget build(BuildContext context) {
    if (_ready) return widget.builder(context);
    final p = _problem;
    return Scaffold(
      appBar: Navigator.canPop(context) ? templateAppBar(context, title: 'Camera view') : null,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: _intro
                ? CameraViewIntro(onContinue: _continue)
                : p == null
                ? const Column(mainAxisSize: MainAxisSize.min, children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Opening the camera'),
                  ])
                : CameraViewProblem(
                    title: switch (p) {
                      _Problem.unsupported => 'Camera view does not work on this phone',
                      _Problem.cameraDenied => 'Camera access is off',
                      _Problem.needsInstall => 'Google Play Services for AR is needed',
                      _Problem.offline => 'Camera view is not set up yet',
                      _Problem.failed => 'Camera view could not start',
                    },
                    detail: switch (p) {
                      _Problem.unsupported =>
                        'The phone does not support ARCore or ARKit. The map still shows your route and data.',
                      _Problem.cameraDenied => 'Camera view draws on the camera image. Allow the camera to use it.',
                      _Problem.needsInstall => 'Finish installing it from Google Play, then try again.',
                      _Problem.offline => 'Connect to the internet once to set up Camera view, then try again.',
                      _Problem.failed => 'Check your internet connection, then try again.',
                    },
                    action: switch (p) {
                      _Problem.unsupported => null,
                      _Problem.cameraDenied => ('Open settings', openAppSettings),
                      _ => ('Try again', _check),
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

/// Penjelasan kenapa Camera view tidak bisa dipakai, dengan satu tindakan.
class CameraViewProblem extends StatelessWidget {
  const CameraViewProblem({super.key, required this.title, required this.detail, this.action});

  final String title, detail;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(title,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
        const SizedBox(height: 8),
        Text(detail, textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.4, color: AppTheme.textSecondary)),
        if (action case (final label, final run)) ...[
          const SizedBox(height: 20),
          FilledButton(onPressed: run, child: Text(label)),
        ],
      ]),
    );
  }
}
