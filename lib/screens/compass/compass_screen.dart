import 'package:flutter/material.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../services/compass/compass_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/compass/compass_panel.dart';

/// Layar tetap menyala, tanpa mematikan wakelock milik pihak lain (tracking latar).
abstract class ScreenAwake {
  Future<bool> isOn();
  Future<void> set(bool on);
}

class WakelockScreenAwake implements ScreenAwake {
  const WakelockScreenAwake();
  @override
  Future<bool> isOn() => WakelockPlus.enabled;
  @override
  Future<void> set(bool on) => on ? WakelockPlus.enable() : WakelockPlus.disable();
}

/// Kompas layar penuh dari menu utama (spec kompas, tasks/spec-locimap-port.md P1 K3): tanpa project dan tanpa internet.
class CompassScreen extends StatefulWidget {
  const CompassScreen({super.key, this.controller, this.awake = const WakelockScreenAwake()});

  /// Untuk test; default controller dengan sensor asli.
  final CompassController? controller;
  final ScreenAwake awake;

  @override
  State<CompassScreen> createState() => _CompassScreenState();
}

class _CompassScreenState extends State<CompassScreen> {
  late final CompassController _controller = widget.controller ?? CompassController();
  bool _turnedOnAwake = false;

  @override
  void initState() {
    super.initState();
    _keepAwake();
  }

  Future<void> _keepAwake() async {
    try {
      if (await widget.awake.isOn()) return;
      await widget.awake.set(true);
      _turnedOnAwake = true;
    } catch (_) {
      // Tanpa wakelock kompas tetap bisa dipakai.
    }
  }

  @override
  void dispose() {
    // Hanya mematikan wakelock yang dinyalakan layar ini (tasks/plan-locimap-port.md P3).
    if (_turnedOnAwake) widget.awake.set(false).catchError((_) {});
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'Compass'),
        body: CompassPanel(controller: _controller),
      );
}
