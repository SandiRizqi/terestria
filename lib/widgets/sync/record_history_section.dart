import 'package:flutter/material.dart';

import '../../models/geo_data_model.dart';
import '../../models/record_history.dart';
import '../../services/record_history_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/relative_time.dart';

/// Bagian "History" di detail titik (tasks/spec-sync-record-history.md): diunduh saat
/// dibuka, tidak tampil untuk titik yang belum pernah terkirim atau server lama.
class RecordHistorySection extends StatefulWidget {
  final GeoData record;

  /// Untuk test; default [RecordHistoryService.fetch].
  final Future<RecordHistoryResult> Function(String id)? load;

  const RecordHistorySection({super.key, required this.record, this.load});

  @override
  State<RecordHistorySection> createState() => _RecordHistorySectionState();
}

class _RecordHistorySectionState extends State<RecordHistorySection> {
  Future<RecordHistoryResult>? _future;

  bool get _everSent => widget.record.isSynced || widget.record.serverUpdatedAt != null;

  @override
  void initState() {
    super.initState();
    if (_everSent) {
      _future = (widget.load ?? RecordHistoryService().fetch)(widget.record.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final future = _future;
    if (future == null) return const SizedBox.shrink();
    return FutureBuilder<RecordHistoryResult>(
      future: future,
      builder: (context, snap) {
        final result = snap.data;
        if (result?.state == HistoryState.unsupported) return const SizedBox.shrink();
        Widget body;
        if (result == null) {
          body = const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          );
        } else if (result.state == HistoryState.offline) {
          body = _muted('Connect to the internet to see the history.');
        } else if (result.state == HistoryState.error) {
          body = _muted('The history could not be loaded.');
        } else if (result.entries.isEmpty) {
          body = _muted('No changes recorded yet.');
        } else {
          body = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final e in result.entries) _row(e)],
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('History',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              const SizedBox(height: 8),
              body,
            ],
          ),
        );
      },
    );
  }

  Widget _muted(String text) =>
      Text(text, style: TextStyle(fontSize: 13, color: AppTheme.textSecondary));

  Widget _row(RecordHistoryEntry e) {
    final at = e.at;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(e.sentence,
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
          if (at != null)
            Text(relativeTime(at.toLocal(), DateTime.now()),
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
          if (e.note != null)
            Text('“${e.note}”', style: TextStyle(fontSize: 13, color: AppTheme.textPrimary)),
          for (final line in e.changeLines)
            Text(line, style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ],
      ),
    );
  }
}
