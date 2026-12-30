import 'package:flutter/material.dart';

import '../../services/assignments/assignment_rules.dart';
import '../../services/assignments/assignment_source.dart';
import '../../services/assignments/assignment_store.dart';
import '../../services/assignments/assignment_sync.dart';
import '../../theme/app_theme.dart';
import '../../utils/relative_time.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/template_parts.dart';
import 'assignment_detail_screen.dart';
import 'widgets/assignment_parts.dart';

/// Pesan setelah gagal atau tidak bisa menyegarkan tugas; null = berhasil.
String? refreshMessage(AssignmentRefresh result) => switch (result) {
      AssignmentRefresh.done => null,
      AssignmentRefresh.notSupported => 'Assignments are not available on this server yet.',
      AssignmentRefresh.failed => 'Could not update. Showing what is saved on this phone.',
    };

/// Daftar tugas milik user (gis-backend tasks/spec-assignments.md §10).
class AssignmentsScreen extends StatefulWidget {
  const AssignmentsScreen(
      {super.key,
      this.source = const AssignmentSource(),
      this.refresh,
      this.changes,
      this.now = DateTime.now});

  final AssignmentSource source;

  /// Untuk test; default [AssignmentSync.refresh].
  final Future<AssignmentRefresh> Function()? refresh;

  /// Untuk test; default [AssignmentStore.changes].
  final ValueNotifier<int>? changes;
  final DateTime Function() now;

  @override
  State<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

class _AssignmentsScreenState extends State<AssignmentsScreen> {
  late final _changes = widget.changes ?? AssignmentStore.instance.changes;
  List<AssignmentView>? _items;
  DateTime? _fetchedAt;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_load);
    _load();
    _refresh(quiet: true);
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final items = await widget.source.list();
    final fetchedAt = await widget.source.fetchedAt();
    if (!mounted) return;
    setState(() {
      _items = items;
      _fetchedAt = fetchedAt;
    });
  }

  Future<void> _refresh({bool quiet = false}) async {
    final result = await (widget.refresh ?? AssignmentSync.instance.refresh)();
    await _load();
    final message = refreshMessage(result);
    if (message != null && !quiet && mounted) showInfoFeedback(context, message, warning: true);
  }

  /// Yang paling dekat tenggatnya dulu; tanpa tenggat di akhir.
  static int _byDue(AssignmentView a, AssignmentView b) {
    final order = (a.assignment.dueOn ?? '9').compareTo(b.assignment.dueOn ?? '9');
    return order != 0 ? order : a.assignment.name.compareTo(b.assignment.name);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final items = _items;
    bool closed(AssignmentView v) => isClosed(currentStatus(v.assignment, now));
    final shown = [...?items?.where((v) => closed(v) == _closed)]..sort(_byDue);
    if (_closed) shown.setAll(0, shown.reversed.toList());
    final closedCount = items?.where(closed).length ?? 0;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Assignments'),
      body: ContentWidth(
        child: items == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 4),
                  AssignmentChips<bool>(
                    options: {
                      false: 'Active ${items.length - closedCount}',
                      true: 'Closed $closedCount',
                    },
                    selected: _closed,
                    onSelected: (v) => setState(() => _closed = v),
                  ),
                  Expanded(
                    child: RefreshIndicator(
                      onRefresh: _refresh,
                      child: ListView(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: EdgeInsets.fromLTRB(
                            16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
                        children: [
                          if (_fetchedAt != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text('Updated ${relativeTime(_fetchedAt!, now)}',
                                  style:
                                      TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                            ),
                          if (shown.isEmpty)
                            _closed
                                ? const AssignmentEmpty(title: 'No closed assignments')
                                : _fetchedAt == null
                                    ? const AssignmentEmpty(
                                        title: 'Assignments not downloaded yet',
                                        text: 'Connect to the internet, then pull down.')
                                    : const AssignmentEmpty(
                                        title: 'No active assignments',
                                        text: 'Work assigned to you shows up here. '
                                            'Pull down to check again.'),
                          for (final v in shown)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _AssignmentCard(v, now: now, onTap: () => _open(v)),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _open(AssignmentView v) async {
    await Navigator.push(
        context,
        MaterialPageRoute<void>(
            builder: (_) => AssignmentDetailScreen(assignmentId: v.assignment.id)));
    await _load();
  }
}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard(this.view, {required this.now, required this.onTap});

  final AssignmentView view;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final a = view.assignment;
    final where = [a.companyName, a.contextLabel].where((s) => s.isNotEmpty).join(' · ');
    return TemplateCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(a.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              ),
              const SizedBox(width: 8),
              AssignmentPill(a, now: now),
            ],
          ),
          if (where.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(where, style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            ),
          const SizedBox(height: 12),
          AssignmentProgress(view.progress, dueOn: a.dueOn),
        ],
      ),
    );
  }
}
