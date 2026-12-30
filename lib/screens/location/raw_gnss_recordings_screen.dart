import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/gps/raw_gnss_recordings.dart';
import '../../services/gps/raw_gnss_reprocessor.dart';
import '../../services/gps_settings_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/share_origin.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/gnss/reprocess_dialog.dart';
import '../../widgets/common/modal_parts.dart';

/// Daftar sesi rekam raw GNSS (RINEX): bagikan, hapus, bersihkan > 30 hari.
class RawGnssRecordingsScreen extends StatefulWidget {
  final RawGnssRecordings recordings;

  /// Pengganti `Share.shareXFiles` untuk test.
  final Future<void> Function(RawGnssSession s)? onShare;

  /// Pengganti mesin olah ulang untuk test.
  final RawGnssReprocessor? reprocessor;

  const RawGnssRecordingsScreen(
      {super.key, required this.recordings, this.onShare, this.reprocessor});

  @override
  State<RawGnssRecordingsScreen> createState() =>
      _RawGnssRecordingsScreenState();
}

class _RawGnssRecordingsScreenState extends State<RawGnssRecordingsScreen> {
  static const cleanupAge = Duration(days: 30);
  List<RawGnssSession>? _sessions;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await widget.recordings.list();
    if (mounted) setState(() => _sessions = all);
  }

  Future<void> _share(RawGnssSession s) async {
    if (widget.onShare != null) return widget.onShare!(s);
    await Share.shareXFiles([for (final p in s.paths) XFile(p)],
        subject: 'Raw GNSS ${s.id} (RINEX 3.04, RTCM3)',
        sharePositionOrigin: shareOriginFor(context));
  }

  Future<void> _process(RawGnssSession s) async {
    final origin = shareOriginFor(context);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReprocessDialog(
        session: s,
        reprocessor: widget.reprocessor ?? RawGnssReprocessor(),
        averageSeconds: GpsSettingsService().settings.phoneRtkAverageSeconds,
        pickBase: () async =>
            (await FilePicker.platform.pickFiles())?.files.firstOrNull?.path,
        onShare: (files) => Share.shareXFiles(
            [for (final f in files) XFile(f)],
            subject: 'Phone RTK ${s.id}, processed again',
            sharePositionOrigin: origin),
      ),
    );
    await _load(); // Phone RTK yang dijeda menutup rekamannya sendiri
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AppAlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel')),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: AppTheme.errorColor),
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Delete')),
          ],
        ),
      ) ??
      false;

  Future<void> _delete(RawGnssSession s) async {
    if (!await _confirm('Delete recording?',
        '${s.id} will be removed from this phone. This cannot be undone.')) {
      return;
    }
    await widget.recordings.delete(s.id);
    await _load();
  }

  Future<void> _cleanup() async {
    if (!await _confirm('Delete old recordings?',
        'Recordings started more than 30 days ago will be removed. This cannot be undone.')) {
      return;
    }
    final n = await widget.recordings.deleteOlderThan(cleanupAge);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Deleted $n old recording(s).')));
    }
    await _load();
  }

  static String _size(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  static String _duration(Duration? d) {
    if (d == null) return 'unfinished';
    return '${d.inMinutes}m ${(d.inSeconds % 60).toString().padLeft(2, '0')}s';
  }

  @override
  Widget build(BuildContext context) {
    final sessions = _sessions;
    final total = sessions?.fold<int>(0, (a, s) => a + s.sizeBytes) ?? 0;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Recordings', actions: [
        TileIconButton(
          icon: Icons.cleaning_services_outlined,
          tooltip: 'Delete recordings older than 30 days',
          onPressed: (sessions?.isEmpty ?? true) ? null : _cleanup,
        ),
        const SizedBox(width: 16),
      ]),
      body: ContentWidth(child: SafeArea(
        bottom: false,
        child: sessions == null
            ? const Center(child: CircularProgressIndicator())
            : sessions.isEmpty
                ? Center(
                    child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No recordings yet. Use the record button on GNSS Status.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  ))
                : ListView(
                    padding: EdgeInsets.fromLTRB(
                        16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
                    children: [
                      Text('${sessions.length} recording(s) · ${_size(total)}',
                          style: TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary)),
                      const SizedBox(height: 8),
                      for (final s in sessions)
                        TemplateGroupCard(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text(s.id,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 14)),
                            subtitle: Text(
                              '${DateFormat('d MMM yyyy HH:mm').format(s.startedAt)}'
                              ' · ${_duration(s.duration)}'
                              ' · ${s.epochs == null ? '' : '${s.epochs} epochs · '}'
                              '${_size(s.sizeBytes)}'
                              '\n${[
                                if (s.systems.isNotEmpty) s.systems.join(', '),
                                s.basePath == null ? 'No corrections recorded' : 'Corrections recorded',
                              ].join(' · ')}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            isThreeLine: true,
                            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                              IconButton(
                                tooltip: 'Process again',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.autorenew),
                                onPressed: () => _process(s),
                              ),
                              IconButton(
                                tooltip: 'Share',
                                visualDensity: VisualDensity.compact,
                                icon: const Icon(Icons.share_outlined),
                                onPressed: () => _share(s),
                              ),
                              IconButton(
                                tooltip: 'Delete',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(Icons.delete_outline,
                                    color: AppTheme.errorText),
                                onPressed: () => _delete(s),
                              ),
                            ]),
                          ),
                        ),
                    ],
                  ),
      )),
    );
  }
}
