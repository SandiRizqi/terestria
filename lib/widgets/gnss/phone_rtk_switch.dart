import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/gps/phone_rtk_controller.dart';
import '../../theme/app_theme.dart';
import '../../utils/ui_feedback.dart';

/// Saklar Phone RTK. Off menghentikan data GNSS mentah, koreksi, dan rekaman
/// (hemat baterai); app memakai GPS HP sampai dinyalakan lagi.
class PhoneRtkSwitch extends StatefulWidget {
  const PhoneRtkSwitch({
    super.key,
    required this.enabled,
    required this.status,
    required this.isCapturing,
    required this.recordingSessions,
    required this.onChanged,
  });

  final ValueListenable<bool> enabled;
  final ValueListenable<PhoneRtkStatus> status;

  /// Titik sedang dirata-rata dari Phone RTK.
  final bool Function() isCapturing;

  /// Jumlah tracking yang merekam dari Phone RTK.
  final int Function() recordingSessions;
  final Future<void> Function(bool on) onChanged;

  @override
  State<PhoneRtkSwitch> createState() => _PhoneRtkSwitchState();
}

class _PhoneRtkSwitchState extends State<PhoneRtkSwitch> {
  bool _busy = false;

  Future<void> _set(bool on) async {
    if (!on) {
      if (widget.isCapturing()) {
        showInfoFeedback(context,
            'A point is being averaged. Wait until it is done, then turn off.',
            warning: true);
        return;
      }
      if (widget.recordingSessions() > 0 && !await _confirmWhileTracking()) {
        return;
      }
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await widget.onChanged(on);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirmWhileTracking() async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Turn off Phone RTK while tracking?'),
          content: const Text('Tracking is recording from Phone RTK. It gets '
              'no new points until you turn Phone RTK on again.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Turn off')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Keep on')),
          ],
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.enabled, widget.status]),
        builder: (context, _) {
          final on = widget.enabled.value;
          final st = widget.status.value;
          final running = switch (st.state) {
            PhoneRtkState.running || PhoneRtkState.starting => true,
            _ => false,
          };
          final needsAccount = on && st.needsAccount;
          return Material(
            color: AppTheme.cardBackground.withValues(alpha: 0.96),
            borderRadius: BorderRadius.circular(12),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 4),
              child: Row(children: [
                Icon(Icons.settings_input_antenna,
                    size: 18,
                    color: on ? AppTheme.primaryGreen : AppTheme.textSecondary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    !on
                        ? 'Phone RTK off · phone GPS'
                        : needsAccount
                            ? 'Phone RTK needs an NTRIP account'
                            : running
                                ? 'Phone RTK on · uses battery'
                                : 'Phone RTK is not running',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary),
                  ),
                ),
                if (on && !running && !needsAccount)
                  TextButton(
                      onPressed: _busy ? null : () => _set(true),
                      child: const Text('Try again')),
                Semantics(
                  label: 'Phone RTK',
                  child: Switch(value: on, onChanged: _busy ? null : _set),
                ),
              ]),
            ),
          );
        },
      );
}
