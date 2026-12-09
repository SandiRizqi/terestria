import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/project_model.dart';
import '../../services/auto_sync_service.dart';
import '../../services/connectivity_service.dart';
import '../../services/readiness/field_readiness.dart';
import '../../services/readiness/field_readiness_service.dart';
import '../../services/settings_service.dart';
import '../../services/sync_service.dart';
import '../../services/tracking/tracking_session_manager.dart';
import '../sync/sync_result_dialog.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
import '../tracking/active_tracking_panel.dart';

/// Kartu status di beranda: tracking aktif, kesiapan lapangan, dan antrean
/// sync (dengan tombol "Sync now"). Data diambil dari [FieldReadinessService]
/// tanpa uji GPS (cepat); sinyal GPS memakai uji lengkap terakhir di layar
/// checklist bila masih berlaku ([homeReadinessSummary]).
/// Subjudul kartu sync saat auto-sync terakhir gagal: sebut alasan pertama
/// (mis. project nonaktif) — ketuk kartu untuk semua alasan.
String lastAutoSyncSubtitle(AutoSyncRun run, String time) =>
    run.reasons.isNotEmpty
        ? 'Last auto-sync $time failed: ${run.reasons.first}'
        : 'Last auto-sync $time: ${run.summary}';

class HomeStatusSection extends StatefulWidget {
  final void Function(Project) onOpenProject;
  final VoidCallback onOpenReadiness;

  /// Untuk test: sumber data kartu (default: cek cepat tanpa GPS).
  final Future<ReadinessInputs> Function()? collect;

  /// Untuk test: uji GPS lengkap terakhir (default:
  /// [FieldReadinessService.lastGpsTest]).
  final GpsTestResult? Function()? lastGpsTest;

  const HomeStatusSection({
    super.key,
    required this.onOpenProject,
    required this.onOpenReadiness,
    this.collect,
    this.lastGpsTest,
  });

  @override
  State<HomeStatusSection> createState() => HomeStatusSectionState();
}

class HomeStatusSectionState extends State<HomeStatusSection> {
  final SyncService _sync = SyncService();
  ReadinessInputs? _inputs;
  bool _loading = false;
  bool _syncing = false;
  String? _progress;
  double? _progressValue;
  bool _online = ConnectivityService().isOnline;
  StreamSubscription<bool>? _onlineSub;
  bool _wasSyncing = false;

  @override
  void initState() {
    super.initState();
    _onlineSub = ConnectivityService().connectivityStream.listen((online) {
      if (mounted) setState(() => _online = online);
    });
    // Sync lain (auto-sync, layar project) selesai → hitung ulang antrean.
    _sync.isSyncing.addListener(_onSyncingChanged);
    refresh();
  }

  @override
  void dispose() {
    _onlineSub?.cancel();
    _sync.isSyncing.removeListener(_onSyncingChanged);
    super.dispose();
  }

  void _onSyncingChanged() {
    final now = _sync.isSyncing.value;
    if (_wasSyncing && !now) refresh();
    _wasSyncing = now;
    if (mounted) setState(() {});
  }

  Future<void> refresh() async {
    if (_loading) return;
    _loading = true;
    try {
      final inputs = await (widget.collect ??
          () => FieldReadinessService()
              .collect(testGps: false, mapFromRecentPosition: true))();
      if (mounted) setState(() => _inputs = inputs);
    } catch (e, st) {
      logWarn('Home status refresh failed', tag: 'HOME', error: e, stack: st);
    } finally {
      _loading = false;
    }
  }

  Future<void> _syncNow() async {
    if (_syncing || _sync.isSyncing.value) return;
    setState(() {
      _syncing = true;
      _progress = 'Starting…';
      _progressValue = null;
    });
    try {
      final result = await _sync.syncAllUnsyncedData(
        onProgress: (message, {done, total}) {
          if (!mounted) return;
          setState(() {
            _progress = message;
            _progressValue =
                (done != null && total != null && total > 0) ? done / total : null;
          });
        },
      );
      if (!mounted) return;
      // Gagal sebagian → dialog berisi alasannya (mis. project nonaktif).
      await showFullSyncResult(context, result, onRetry: _syncNow);
    } catch (e, st) {
      if (mounted) {
        showErrorFeedback(context, 'Sync failed',
            error: e, stack: st, tag: 'HOME');
      }
    } finally {
      if (mounted) {
        setState(() {
          _syncing = false;
          _progress = null;
          _progressValue = null;
        });
      }
    }
    await refresh();
  }

  /// Ubin status berwarna tipis (gaya template): label kecil berikon, judul,
  /// subjudul. Dipakai berdampingan dengan ubin tracking.
  Widget _statusTile({
    required Color color,
    required IconData icon,
    required String label,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
  }) {
    final radius = BorderRadius.circular(18);
    return Material(
      color: color.withValues(alpha: 0.12),
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(icon, size: 18, color: color),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color.lerp(color, Colors.black, 0.35),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(title,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary)),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle,
                    style: TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondary)),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _readinessTile(ReadinessInputs inputs) {
    final summary = homeReadinessSummary(inputs,
        lastGpsTest: (widget.lastGpsTest ??
            () => FieldReadinessService.lastGpsTest)());
    final (color, icon) = switch (summary.level) {
      ReadinessLevel.problem => (AppTheme.errorColor, Icons.error_rounded),
      ReadinessLevel.warning =>
        (AppTheme.warningColor, Icons.warning_amber_rounded),
      _ => (
          AppTheme.primaryGreen,
          summary.gpsTested
              ? Icons.verified_rounded
              : Icons.check_circle_outline_rounded
        ),
    };
    return _statusTile(
      color: color,
      icon: icon,
      label: 'Readiness',
      title: summary.title,
      subtitle: summary.subtitle,
      onTap: widget.onOpenReadiness,
    );
  }

  /// Kartu hijau di atas beranda (template): antrean sync + Sync now.
  Widget _syncCard(ReadinessInputs inputs) {
    final records = inputs.unsyncedRecords;
    final photos = inputs.pendingPhotos;
    final busy = _syncing || _sync.isSyncing.value;
    final autoSync = SettingsService().settings.autoSyncWhenOnline;
    final lastAuto = AutoSyncService.instance.lastRun.value;
    final allSynced = records == 0 && photos == 0 && !busy;

    final parts = [
      if (records > 0) '$records record${records == 1 ? '' : 's'}',
      if (photos > 0) '$photos photo${photos == 1 ? '' : 's'}',
    ];
    final String title;
    String? subtitle;
    if (allSynced) {
      title = 'Everything is synced';
      subtitle = autoSync ? 'Auto-sync is on' : null;
    } else {
      title = parts.isEmpty ? 'Syncing…' : '${parts.join(' · ')} waiting';
      if (busy) {
        subtitle = _progress ?? 'Syncing in the background…';
      } else if (!_online) {
        subtitle = 'Offline — your data is safe on this phone';
      } else if (lastAuto != null && !lastAuto.ok) {
        final t = TimeOfDay.fromDateTime(lastAuto.at).format(context);
        subtitle = lastAutoSyncSubtitle(lastAuto, t);
      } else if (autoSync) {
        subtitle = 'Auto-sync will upload these when online';
      }
    }
    final failedAuto = !allSynced &&
        !busy &&
        lastAuto != null &&
        !lastAuto.ok &&
        lastAuto.reasons.isNotEmpty;

    final radius = BorderRadius.circular(24);
    return Material(
      color: AppTheme.primaryGreen,
      borderRadius: radius,
      child: InkWell(
        borderRadius: radius,
        // Ketuk → semua alasan auto-sync terakhir gagal.
        onTap: failedAuto
            ? () => showSyncProblemsDialog(
                  context,
                  title: 'Last auto-sync did not finish',
                  summary: lastAuto.summary,
                  errors: lastAuto.reasons,
                )
            : null,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      allSynced
                          ? Icons.cloud_done_rounded
                          : Icons.cloud_upload_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: Colors.white)),
                        if (subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(subtitle,
                              style: TextStyle(
                                  fontSize: 13,
                                  color:
                                      Colors.white.withValues(alpha: 0.85))),
                        ],
                      ],
                    ),
                  ),
                  if (!allSynced) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: busy || !_online ? null : _syncNow,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        backgroundColor: AppTheme.cardBackground,
                        foregroundColor: AppTheme.primaryGreen,
                        disabledBackgroundColor:
                            Colors.white.withValues(alpha: 0.2),
                        disabledForegroundColor:
                            Colors.white.withValues(alpha: 0.7),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white))
                          : const Text('Sync now',
                              style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ],
              ),
              if (busy)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: LinearProgressIndicator(
                    value: _progressValue,
                    minHeight: 4,
                    color: Colors.white,
                    backgroundColor: AppTheme.cardBackground.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inputs = _inputs;
    final manager = TrackingSessionManager.instance;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (inputs == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: LinearProgressIndicator(minHeight: 3),
          )
        else
          _syncCard(inputs),
        // Tracking (sembunyi bila tak ada sesi) & kesiapan berdampingan.
        ListenableBuilder(
          listenable: manager,
          builder: (context, _) {
            final tracking = manager.activeCount > 0;
            if (!tracking && inputs == null) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.only(top: 10),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (tracking)
                      Expanded(
                        child: ActiveTrackingBanner(
                          compact: true,
                          padding: EdgeInsets.zero,
                          onTap: () => showActiveTrackingPanel(
                            context,
                            onOpenProject: widget.onOpenProject,
                          ),
                        ),
                      ),
                    if (tracking && inputs != null) const SizedBox(width: 10),
                    if (inputs != null) Expanded(child: _readinessTile(inputs)),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
