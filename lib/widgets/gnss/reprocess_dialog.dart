import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/gps/raw_gnss_recordings.dart';
import '../../services/gps/raw_gnss_reprocessor.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import 'phone_rtk_guard.dart';
import '../common/modal_parts.dart';

/// Olah ulang satu rekaman: pilih base, kemajuan, lalu ringkasan hasil.
class ReprocessDialog extends StatefulWidget {
  const ReprocessDialog({
    super.key,
    required this.session,
    required this.reprocessor,
    required this.pickBase,
    required this.onShare,
    required this.averageSeconds,
    this.mayInterrupt = mayInterruptPhoneRtk,
  });

  final RawGnssSession session;
  final RawGnssReprocessor reprocessor;

  /// Path berkas base pilihan user; null = batal memilih.
  final Future<String?> Function() pickBase;
  final Future<void> Function(List<String> files) onShare;
  final int averageSeconds;

  /// Phone RTK dijeda selama olah ulang; false = user membatalkan.
  final Future<bool> Function(BuildContext) mayInterrupt;

  @override
  State<ReprocessDialog> createState() => _ReprocessDialogState();
}

class _ReprocessDialogState extends State<ReprocessDialog> {
  bool _running = false;
  double _progress = 0;
  String? _error;
  ReprocessResult? _result;
  Timer? _poll;

  @override
  void dispose() {
    _poll?.cancel();
    if (_running) unawaited(widget.reprocessor.cancel());
    super.dispose();
  }

  Future<void> _start({bool pick = false}) async {
    final base = pick ? await widget.pickBase() : null;
    if (!mounted || (pick && base == null)) return;
    if (!await widget.mayInterrupt(context) || !mounted) return;
    setState(() {
      _running = true;
      _progress = 0;
      _error = null;
    });
    _poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      final p = await widget.reprocessor.progress();
      if (mounted && _running) setState(() => _progress = p);
    });
    ReprocessResult? result;
    String? error;
    try {
      result = await widget.reprocessor.run(widget.session,
          basePath: base, averageSeconds: widget.averageSeconds);
    } on RawGnssException catch (e) {
      error = e.message;
    } catch (e) {
      error = 'Could not process the recording: $e';
    }
    _poll?.cancel();
    _running = false;
    if (!mounted) return;
    setState(() {
      _result = result;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return AppAlertDialog(
      title: Text(r == null ? 'Process recording' : 'Result'),
      content: SingleChildScrollView(
        child: _running
            ? _progressBody()
            : r == null
                ? _introBody()
                : _resultBody(r),
      ),
      actions: [
        if (r != null)
          TextButton(
              onPressed: () => widget.onShare(r.files),
              child: const Text('Share result')),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(r == null ? 'Cancel' : 'Close'),
        ),
      ],
    );
  }

  Widget _progressBody() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LinearProgressIndicator(value: _progress == 0 ? null : _progress),
          const SizedBox(height: 12),
          const Text('Phone RTK is paused until this is done.'),
        ],
      );

  Widget _introBody() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Calculates the positions of this recording again. '
              'Your records are not changed; the result is a separate file.'),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: AppTheme.errorText)),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: widget.session.basePath == null ? null : _start,
            child: const Text('Use recorded corrections'),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () => _start(pick: true),
            child: const Text('Choose a base file…'),
          ),
          const SizedBox(height: 8),
          Text('RINEX observation or RTCM3 from a station near the survey.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ],
      );

  Widget _resultBody(ReprocessResult r) {
    String pct(int n) =>
        r.epochs == 0 ? '0%' : '${(100 * n / r.epochs).round()}%';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${r.positions} positions from ${r.epochs} epochs'),
        Text('Fix ${pct(r.fix)} · Float ${pct(r.float)} · DGPS ${pct(r.dgps)}'),
        const SizedBox(height: 12),
        if (r.points.isEmpty)
          Text('No averaged Phone RTK points were taken during this recording.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary))
        else ...[
          const Text('Points taken during this recording',
              style: TextStyle(fontWeight: FontWeight.w700)),
          for (final p in r.points.take(20))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Record ${_short(p.record.id)}: moves ${p.shift.toStringAsFixed(2)} m'
                ' · ${p.after.fixQuality?.toUpperCase()}'
                ' ±${p.after.accuracy?.toStringAsFixed(2)} m',
                style: const TextStyle(fontSize: 13),
              ),
            ),
          if (r.points.length > 20)
            Text('and ${r.points.length - 20} more in the file'),
        ],
      ],
    );
  }

  static String _short(String id) => id.length <= 8 ? id : id.substring(0, 8);
}
