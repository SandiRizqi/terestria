import 'package:flutter/material.dart';

import '../../services/gps/force_full_gnss.dart';
import '../../services/gps/raw_gnss_capability.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Status "Force full GNSS measurements" (On / Off / tidak terbaca) dengan cara
/// mengubahnya. Petunjuk langkah demi langkah langsung tampil bila setelan itu
/// dibutuhkan (Android 9-11). Status dibaca ulang setiap app kembali ke depan
/// (mis. setelah user dari Settings).
class ForceFullGnssCard extends StatefulWidget {
  /// Status & API Android; default dari [RawGnssService]. Null = bukan Android.
  final Future<({DeveloperGnssStatus status, int api})?> Function()? load;

  /// Buka layar Settings; default dari [RawGnssService].
  final Future<bool> Function(GuideAction action)? open;

  /// Nyalakan setelan langsung; default dari [RawGnssService].
  final Future<Map<dynamic, dynamic>?> Function(bool)? setForceFullGnss;

  const ForceFullGnssCard({
    super.key,
    this.load,
    this.open,
    this.setForceFullGnss,
  });

  @override
  State<ForceFullGnssCard> createState() => _ForceFullGnssCardState();
}

class _ForceFullGnssCardState extends State<ForceFullGnssCard>
    with WidgetsBindingObserver {
  ForceFullGnssGuide? _guide;
  bool _changing = false;

  ({DeveloperGnssStatus status, int api})? _read;
  bool _showSteps = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    try {
      final r = await (widget.load ?? RawGnssService.instance.developerSettings)();
      if (!mounted) return;
      setState(() {
        _guide = r == null ? null : forceFullGnssGuide(r.status, api: r.api);
        _read = r;
      });
    } catch (_) {
      // Status tak terbaca (build tanpa plugin): tidak menampilkan apa-apa.
    }
  }

  Future<void> _open(GuideAction action) async {
    final opened = await (widget.open ?? RawGnssService.instance.openSettings)(action);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Could not open Settings. Open it from the home screen.')));
    }
  }

  Future<void> _set(bool on) async {
    setState(() => _changing = true);
    Map<dynamic, dynamic>? r;
    try {
      r = await (widget.setForceFullGnss ??
          RawGnssService.instance.setForceFullGnss)(on);
    } catch (e) {
      r = {'error': '$e'};
    }
    if (!mounted) return;
    setState(() => _changing = false);
    if (r?['success'] != true) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('${r?['error'] ?? 'The setting could not be changed.'}'),
          backgroundColor: AppTheme.errorColor));
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final read = _read;
    if (read == null) return const SizedBox.shrink();
    final g = _guide;
    if (g == null || (!g.required && !_showSteps)) return _state(read, g);
    final color = g.required ? AppTheme.errorColor : AppTheme.warningColor;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.developer_mode_rounded, color: color, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(g.title,
                  style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary)),
            ),
          ]),
          const SizedBox(height: 6),
          Text(g.why,
              style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
          const SizedBox(height: 10),
          for (var i = 0; i < g.steps.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  child: Text('${i + 1}',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Colors.white)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(g.steps[i],
                      style: TextStyle(fontSize: 13, color: AppTheme.textPrimary)),
                ),
              ]),
            ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            if (g.canTurnOn)
              FilledButton.icon(
                onPressed: _changing ? null : () => _set(true),
                icon: const Icon(Icons.toggle_on, size: 18),
                label: const Text('Turn on now'),
              ),
            FilledButton.icon(
              onPressed: () => _open(g.action),
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text(g.actionLabel),
            ),
            TextButton(onPressed: _refresh, child: const Text('Check again')),
          ]),
        ],
      ),
    );
  }

  /// Ringkasan; [g] null = setelan menyala.
  Widget _state(({DeveloperGnssStatus status, int api}) read, ForceFullGnssGuide? g) {
    final on = g == null;
    final needed = read.api < fullTrackingRequestApi;
    final title = on
        ? 'Force full GNSS measurements is on'
        : g.unknown
            ? 'Force full GNSS measurements: unknown'
            : 'Force full GNSS measurements is off';
    final detail = needed
        ? 'Phone RTK needs it on this Android version. It only matters while '
            'an app reads raw satellite data, so turning Phone RTK off is '
            'enough to save battery.'
        : on
            ? 'Not needed on this phone: Terestria asks for continuous GNSS '
                'itself while Phone RTK is on. You can turn this off.'
            : g.unknown
                ? 'This phone does not let apps read this setting. It is not '
                    'needed here and can stay off.'
                : 'Not needed on this phone. Turn it on only if Phone RTK '
                    'keeps losing Float.';
    final canWrite = read.status.canWrite;
    return TemplateGroupCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Icon(on ? Icons.toggle_on : Icons.toggle_off_outlined,
                color: on ? AppTheme.primaryGreen : AppTheme.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(detail,
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed: _changing
                  ? null
                  : canWrite
                      ? () => _set(!on)
                      : on
                          ? () => _open(GuideAction.openDeveloperOptions)
                          : () => setState(() => _showSteps = true),
              child: Text(canWrite
                  ? (on ? 'Turn off' : 'Turn on now')
                  : on
                      ? 'Turn off in Developer options'
                      : 'How to turn it on'),
            ),
          ),
        ],
      ),
    );
  }
}
