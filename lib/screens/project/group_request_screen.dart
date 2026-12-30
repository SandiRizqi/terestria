import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/group_request.dart';
import '../../models/project_model.dart';
import '../../services/group_requests/group_request_controller.dart';
import '../../services/group_requests/group_request_sync.dart';
import '../../services/sync_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/relative_time.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/project/group_request_status.dart';
import '../../widgets/common/modal_parts.dart';

/// Project groups satu project: status permintaan dan group yang bisa dipilih.
class ProjectGroupsScreen extends StatefulWidget {
  final Project project;

  /// Jumlah titik project di HP ini (untuk peringatan ganti nama field).
  final int recordCount;

  /// Untuk test; default layanan app.
  final GroupRequestSync? sync;
  final Future<void> Function(String projectId)? send;
  final Future<Project?> Function(String projectId)? refreshProject;

  const ProjectGroupsScreen(
      {super.key,
      required this.project,
      required this.recordCount,
      this.sync,
      this.send,
      this.refreshProject});

  @override
  State<ProjectGroupsScreen> createState() => _ProjectGroupsScreenState();
}

class _ProjectGroupsScreenState extends State<ProjectGroupsScreen> {
  late final _controller = GroupRequestController(widget.project.id, sync: widget.sync);
  final _search = TextEditingController();
  late Project _project = widget.project;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    _search.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  /// Salinan di HP tampil dulu; daftar terbaru menyusul bila ada koneksi.
  Future<void> _load() async {
    await _controller.reload();
    if (mounted) setState(() => _loading = !_controller.supported);
    await _controller.sync.refreshGroups(force: true);
    await _controller.reload();
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _sendQueue() =>
      (widget.send ?? SyncService().sendGroupRequests)(widget.project.id);

  Future<void> _open(OpenGroup group) async {
    final sent = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => SendGroupRequestScreen(
        project: _project,
        group: group,
        recordCount: widget.recordCount,
        sync: _controller.sync,
        refreshProject: widget.refreshProject ?? SyncService().refreshProjectFromServer,
        onProjectChanged: (p) => setState(() => _project = p),
      ),
    ));
    if (sent != true || !mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Request to join ${group.name} saved.')));
    unawaited(_sendQueue());
  }

  Future<void> _cancel(GroupRequest request) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Cancel this request?'),
        content: Text('The project will not be added to ${request.groupName}. '
            'You can send a new request later.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep it')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _controller.sync.cancel(request);
    unawaited(_sendQueue());
  }

  @override
  Widget build(BuildContext context) {
    final requests = _controller.requests;
    final list = _controller.groups;
    final groups = list?.groups ?? const <OpenGroup>[];
    final byId = {for (final g in groups) g.id: g};
    final query = _search.text.trim().toLowerCase();
    final requested = {for (final r in requests) r.groupId};
    final available = [
      for (final g in groups)
        if (!requested.contains(g.id) &&
            (query.isEmpty ||
                g.name.toLowerCase().contains(query) ||
                g.description.toLowerCase().contains(query)))
          (g, g.check(_project)),
    ]..sort((a, b) => a.$2.fits == b.$2.fits
        ? a.$1.name.toLowerCase().compareTo(b.$1.name.toLowerCase())
        : (a.$2.fits ? -1 : 1));

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Project groups'),
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
                16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              if (requests.isNotEmpty) ...[
                const TemplateSectionLabel('Your requests',
                    padding: EdgeInsets.fromLTRB(4, 0, 4, 8)),
                for (final r in requests)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: GroupRequestCard(
                      request: r,
                      onCancel: () => _cancel(r),
                      onSendAgain:
                          byId[r.groupId] == null ? null : () => _open(byId[r.groupId]!),
                    ),
                  ),
                const SizedBox(height: 14),
              ],
              const TemplateSectionLabel('Choose a group',
                  padding: EdgeInsets.fromLTRB(4, 0, 4, 8)),
              if (groups.isNotEmpty) ...[
                TemplateSearchField(
                  controller: _search,
                  hintText: 'Search groups',
                  onChanged: (_) => setState(() {}),
                  onClear: () => setState(() {}),
                ),
                const SizedBox(height: 10),
              ],
              for (final (group, compat) in available)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _GroupCard(group: group, fits: compat.fits, onTap: () => _open(group)),
                ),
              if (available.isEmpty) _emptyText(groups, query),
              if (list != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
                  child: Text('List updated ${relativeTime(list.fetchedAt, DateTime.now())}',
                      style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _emptyText(List<OpenGroup> groups, String query) {
    if (_loading) {
      return const Padding(
          padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    }
    final text = _controller.groups == null
        ? 'The list of groups could not be loaded. Connect to the internet and open this page again.'
        : groups.isEmpty
            ? 'No project group accepts requests now. Ask an admin to open one.'
            : query.isNotEmpty
                ? 'No group matches your search.'
                : 'This project has a request for every open group.';
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
      child: Text(text, style: TextStyle(height: 1.4, color: AppTheme.textSecondary)),
    );
  }
}

class _GroupCard extends StatelessWidget {
  final OpenGroup group;
  final bool fits;
  final VoidCallback onTap;

  const _GroupCard({required this.group, required this.fits, required this.onTap});

  @override
  Widget build(BuildContext context) => TemplateCard(
        onTap: onTap,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(group.name,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary)),
                  if (group.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(group.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                  ],
                  const SizedBox(height: 8),
                  StatusPill(
                    label: fits ? 'Fits' : 'Needs changes',
                    color: fits ? AppTheme.successColor : AppTheme.warningColor,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
          ],
        ),
      );
}

/// Kecocokan project dengan satu group, lalu kirim permintaannya. Menutup diri dengan `true`
/// setelah permintaan diantrekan.
class SendGroupRequestScreen extends StatefulWidget {
  final Project project;
  final OpenGroup group;
  final int recordCount;
  final GroupRequestSync sync;

  /// Form terbaru dari server; null bila tidak bisa diambil.
  final Future<Project?> Function(String projectId) refreshProject;
  final ValueChanged<Project>? onProjectChanged;

  const SendGroupRequestScreen({
    super.key,
    required this.project,
    required this.group,
    required this.recordCount,
    required this.sync,
    required this.refreshProject,
    this.onProjectChanged,
  });

  @override
  State<SendGroupRequestScreen> createState() => _SendGroupRequestScreenState();
}

class _SendGroupRequestScreenState extends State<SendGroupRequestScreen> {
  static const _noteMax = 500;

  final _note = TextEditingController();
  late Project _project = widget.project;
  bool _sending = false;
  bool _checking = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  /// Form project yang sudah ada terkunci di HP dan diubah lewat WebGIS: ambil versi terbarunya.
  Future<void> _checkAgain() async {
    setState(() => _checking = true);
    final updated = await widget.refreshProject(_project.id);
    if (!mounted) return;
    setState(() {
      _checking = false;
      if (updated != null) _project = updated;
    });
    if (updated != null) widget.onProjectChanged?.call(updated);
    final text = updated == null
        ? 'The latest form could not be loaded. Check your internet and try again.'
        : widget.group.check(updated).fits
            ? 'This project fits the group now.'
            : 'The form still needs changes.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send() async {
    setState(() => _sending = true);
    final saved = await widget.sync.queue(_project, widget.group, note: _note.text);
    if (!mounted) return;
    if (saved != null) return Navigator.of(context).pop(true);
    setState(() => _sending = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Sign in again to send this request.')));
  }

  @override
  Widget build(BuildContext context) {
    final compat = widget.group.check(_project);
    final renames = widget.recordCount > 0 && compat.errors.any((i) => i.isRename);
    // Jenis geometri terkunci setelah project dibuat, jadi mengedit tidak menolong.
    final wrongGeometry = compat.errors.any((i) => i.code == 'geometry_mismatch');
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Add to project group'),
      body: SafeArea(
        bottom: false,
        child: ContentWidth(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
                16, 8, 16, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              Text(widget.group.name,
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w800, color: AppTheme.textPrimary)),
              if (widget.group.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(widget.group.description,
                    style: TextStyle(height: 1.4, color: AppTheme.textSecondary)),
              ],
              const SizedBox(height: 16),
              if (compat.fits)
                _section('This project fits the group', const [])
              else if (wrongGeometry)
                _section('This project cannot join this group', [
                  CompatIssueList(
                      compat.errors.where((i) => i.code == 'geometry_mismatch').toList(),
                      isError: true),
                ])
              else
                _section('Change this project first', [
                  CompatIssueList(compat.errors, isError: true),
                  if (renames)
                    _text('Existing points keep their values under the old field name.'),
                  const SizedBox(height: 10),
                  _text(_project.isSynced
                      ? 'Change the form in WebGIS, then check again here.'
                      : 'Sync this project, change the form in WebGIS, then check again here.'),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: _checking ? null : _checkAgain,
                    child: Text(_checking ? 'Checking...' : 'Check again'),
                  ),
                ]),
              if (compat.warnings.isNotEmpty && !wrongGeometry) ...[
                const SizedBox(height: 12),
                _section('Good to know', [CompatIssueList(compat.warnings, isError: false)]),
              ],
              if (compat.fits) ...[
                const SizedBox(height: 20),
                const FormSectionLabel('Note for the admin (optional)'),
                TextField(
                  controller: _note,
                  maxLength: _noteMax,
                  minLines: 2,
                  maxLines: 5,
                  decoration: InputDecoration(
                      filled: true,
                      fillColor: AppTheme.cardBackground,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
                ),
                const SizedBox(height: 12),
                _text('If approved, everyone in this group can see this project and add data '
                    'to it.'),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: compat.fits && !_sending ? _send : null,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                child: const Text('Send request'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _text(String text) =>
      Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textPrimary));

  Widget _section(String title, List<Widget> children) => TemplateCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
            if (children.isNotEmpty) const SizedBox(height: 10),
            ...children,
          ],
        ),
      );
}
