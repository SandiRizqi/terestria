import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/connectivity_service.dart';
import '../../services/tile_providers/sqlite_cached_tile_provider.dart';
import '../../theme/app_theme.dart';

/// Memuat ulang layer tile saat sinyal kembali. flutter_map tidak meminta lagi
/// tile yang gagal selama peta tidak digeser, jadi petanya tetap abu-abu.
///
/// `TileLayer.reset` tidak dipakai: flutter_map 7 tidak pernah mendengarkannya.
/// [builder], bukan widget jadi: layer yang dilepas menutup klien HTTP-nya.
class ReloadOnReconnect extends StatefulWidget {
  final Widget Function() builder;

  @visibleForTesting
  final Stream<bool>? onlineChanges;

  const ReloadOnReconnect({super.key, required this.builder, this.onlineChanges});

  @override
  State<ReloadOnReconnect> createState() => _ReloadOnReconnectState();
}

class _ReloadOnReconnectState extends State<ReloadOnReconnect> {
  StreamSubscription<bool>? _sub;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _sub = (widget.onlineChanges ?? ConnectivityService().connectivityStream).listen((online) {
      if (!online || !mounted) return;
      SqliteCachedTileProvider.recheckConnection();
      setState(() => _generation++);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: ValueKey(_generation), child: widget.builder());
}

/// Alasan sebagian peta kosong selama tidak ada sinyal.
class OfflineMapNotice extends StatefulWidget {
  const OfflineMapNotice({super.key, this.onlineChanges, this.offline});

  @visibleForTesting
  final Stream<bool>? onlineChanges;
  @visibleForTesting
  final bool? offline;

  @override
  State<OfflineMapNotice> createState() => _OfflineMapNoticeState();
}

class _OfflineMapNoticeState extends State<OfflineMapNotice> {
  final _service = ConnectivityService();
  StreamSubscription<bool>? _sub;

  // Belum dipantau = belum diketahui, jadi tidak disebut offline.
  late bool _offline = widget.offline ?? (_service.isMonitoring && !_service.isOnline);

  @override
  void initState() {
    super.initState();
    _sub = (widget.onlineChanges ?? _service.connectivityStream).listen((online) {
      if (mounted) setState(() => _offline = !online);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_offline) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Container(
        margin: const EdgeInsets.only(bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: AppTheme.cardBackground.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.wifi_off, size: 16, color: AppTheme.textPrimary),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                'No signal. Only saved map areas are shown.',
                style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
