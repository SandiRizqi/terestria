import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/assignments/assignment_rules.dart';
import '../../services/assignments/assignment_source.dart';
import '../../services/assignments/assignment_store.dart';
import '../../services/assignments/assignment_sync.dart';
import '../../services/connectivity_service.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Kartu Assignments di beranda. Tidak tampil sampai server yang mendukung tugas menjawab.
class AssignmentsCard extends StatefulWidget {
  const AssignmentsCard(
      {super.key,
      required this.onOpen,
      this.source = const AssignmentSource(),
      this.refresh,
      this.changes,
      this.online,
      this.now = DateTime.now});

  final VoidCallback onOpen;
  final AssignmentSource source;

  /// Untuk test; default [AssignmentSync.refreshIfDue].
  final Future<void> Function()? refresh;

  /// Untuk test; default [AssignmentStore.changes].
  final ValueNotifier<int>? changes;

  /// Untuk test; default [ConnectivityService.connectivityStream].
  final Stream<bool>? online;
  final DateTime Function() now;

  @override
  State<AssignmentsCard> createState() => AssignmentsCardState();
}

class AssignmentsCardState extends State<AssignmentsCard> {
  late final _changes = widget.changes ?? AssignmentStore.instance.changes;
  String? _summary;
  StreamSubscription<bool>? _onlineSub;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_load);
    // Saat app baru dibuka status koneksi belum diketahui, jadi pengecekan pertama dilewati.
    _onlineSub = (widget.online ?? ConnectivityService().connectivityStream).listen((online) {
      if (online) refresh();
    });
    refresh();
  }

  @override
  void dispose() {
    _onlineSub?.cancel();
    _changes.removeListener(_load);
    super.dispose();
  }

  /// Baca dari HP dulu, lalu tanya server bila sudah waktunya.
  Future<void> refresh() async {
    await _load();
    await (widget.refresh ?? AssignmentSync.instance.refreshIfDue)();
  }

  Future<void> _load() async {
    String? summary;
    try {
      if (await widget.source.fetchedAt() != null) {
        final now = widget.now();
        final active = [
          for (final v in await widget.source.list())
            if (!isClosed(currentStatus(v.assignment, now))) v,
        ];
        final overdue = active.where((v) => isOverdue(v.assignment, now)).length;
        final left =
            active.fold(0, (sum, v) => sum + v.progress.total - v.progress.done);
        summary = active.isEmpty
            ? 'Nothing assigned to you'
            : [
                '${active.length} active',
                left == 0 ? 'all targets done' : '$left ${left == 1 ? 'target' : 'targets'} left',
                if (overdue > 0) '$overdue overdue',
              ].join(' · ');
      }
    } catch (_) {
      // Informasi tambahan: gagal dibaca, kartunya tidak ditampilkan.
    }
    if (mounted) setState(() => _summary = summary);
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    if (summary == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        onTap: widget.onOpen,
        child: Row(
          children: [
            const IconTile(
                icon: Icons.assignment_rounded, color: AppTheme.primaryGreen, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Assignments',
                      style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary)),
                  Text(summary, style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
          ],
        ),
      ),
    );
  }
}
