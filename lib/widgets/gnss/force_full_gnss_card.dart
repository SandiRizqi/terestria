import 'package:flutter/material.dart';

import '../../services/gps/force_full_gnss.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Petunjuk langkah demi langkah bila Developer options atau "Force full GNSS
/// measurements" belum aktif. Status dibaca ulang setiap app kembali ke depan
/// (mis. setelah user dari Settings); kartu hilang bila semuanya sudah aktif.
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

  /// Setelan menyala dan app boleh mematikannya.
  bool _canTurnOff = false;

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
        _canTurnOff =
            r != null && r.status.canWrite && r.status.forceFullGnss == true;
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
    final g = _guide;
    if (g == null) {
      if (!_canTurnOff) return const SizedBox.shrink();
      return TemplateGroupCard(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
        child: Row(children: [
          const Icon(Icons.check_circle, color: AppTheme.primaryGreen, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: Text('Force full GNSS measurements is on',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ),
          TextButton(
            onPressed: _changing ? null : () => _set(false),
            child: const Text('Turn off'),
          ),
        ]),
      );
    }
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
}
