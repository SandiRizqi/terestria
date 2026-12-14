import 'package:flutter/material.dart';

import '../../services/needs_fixing_source.dart';
import '../../services/sync_service.dart';
import '../../theme/app_theme.dart';

/// Banner beranda: "N points need fixing" → layar Needs fixing. Tidak tampil bila 0. Dihitung
/// ulang setiap sync selesai dan saat [NeedsFixingBannerState.refresh] dipanggil.
class NeedsFixingBanner extends StatefulWidget {
  final VoidCallback onOpen;

  /// Untuk test; default [NeedsFixingSource.count].
  final Future<int> Function()? count;

  /// Untuk test; default [SyncService.isSyncing].
  final ValueNotifier<bool>? syncing;

  const NeedsFixingBanner({super.key, required this.onOpen, this.count, this.syncing});

  @override
  State<NeedsFixingBanner> createState() => NeedsFixingBannerState();
}

class NeedsFixingBannerState extends State<NeedsFixingBanner> {
  int _count = 0;
  late final ValueNotifier<bool> _syncing = widget.syncing ?? SyncService().isSyncing;

  @override
  void initState() {
    super.initState();
    _syncing.addListener(_onSyncing);
    refresh();
  }

  @override
  void dispose() {
    _syncing.removeListener(_onSyncing);
    super.dispose();
  }

  void _onSyncing() {
    if (!_syncing.value) refresh();
  }

  Future<void> refresh() async {
    try {
      final n = await (widget.count ?? const NeedsFixingSource().count)();
      if (mounted) setState(() => _count = n);
    } catch (_) {
      // Informasi tambahan: gagal dihitung → tidak ditampilkan.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_count == 0) return const SizedBox.shrink();
    final label = _count == 1 ? '1 point needs fixing' : '$_count points need fixing';
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: AppTheme.errorColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: widget.onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              children: [
                const Icon(Icons.build_circle_outlined, color: AppTheme.errorColor),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(label,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, color: AppTheme.errorColor, fontSize: 14.5)),
                ),
                const Icon(Icons.chevron_right_rounded, color: AppTheme.errorColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
