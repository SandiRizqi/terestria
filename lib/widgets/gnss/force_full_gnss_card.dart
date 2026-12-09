import 'package:flutter/material.dart';

import '../../services/gps/force_full_gnss.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';

/// Petunjuk langkah demi langkah bila Developer options atau "Force full GNSS
/// measurements" belum aktif. Status dibaca ulang setiap app kembali ke depan
/// (mis. setelah user dari Settings); kartu hilang bila semuanya sudah aktif.
class ForceFullGnssCard extends StatefulWidget {
  /// Status & API Android; default dari [RawGnssService]. Null = bukan Android.
  final Future<({DeveloperGnssStatus status, int api})?> Function()? load;

  /// Buka layar Settings; default dari [RawGnssService].
  final Future<bool> Function(GuideAction action)? open;

  /// Toggle Force Full GNSS; default dari [RawGnssService].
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
  bool _isLoading = false;
  bool _isToggleLoading = false;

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
      setState(() => _guide = r == null ? null : forceFullGnssGuide(r.status, api: r.api));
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

  Future<void> _toggleForceFullGnss(bool enabled) async {
    if (enabled == null) return;

    setState(() => _isToggleLoading = true);
    try {
      final result = await (widget.setForceFullGnss ?? RawGnssService.instance.setForceFullGnss)(enabled);
      if (!mounted) return;

      if (result != null && result['success'] == true) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Force Full GNSS ${enabled ? 'ON' : 'OFF'}'),
            backgroundColor: Colors.green,
            duration: const Duration(seconds: 2),
          ),
        );
        // Refresh status setelah toggle
        await Future.delayed(const Duration(milliseconds: 500));
        await _refresh();
      } else {
        final error = result?['error'] ?? 'Gagal mengubah setelan';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $error'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isToggleLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final g = _guide;
    if (g == null) return const SizedBox.shrink();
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
          const SizedBox(height: 12),
          if (g.unknown)
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.blue[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.blue.shade200),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info, color: Colors.blue, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This phone does not let apps read or change this setting. '
                      'Please check manually in Developer options.',
                      style: TextStyle(fontSize: 12, color: Colors.blue.shade800),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            // Toggle switch for Force Full GNSS
            Row(
              children: [
                Expanded(
                  child: SwitchListTile(
                    title: Text(
                      'Force Full GNSS Measurements',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                    subtitle: Text(
                      '${g.forceFullGnss ?? false ? 'ON - GNSS always active (uses more battery)' : 'OFF - GNSS powers down between fixes'}',
                      style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                    value: g.forceFullGnss ?? false,
                    onChanged: _isToggleLoading ? null : _toggleForceFullGnss,
                    activeColor: color,
                    disabledColor: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          Wrap(spacing: 8, runSpacing: 4, children: [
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
