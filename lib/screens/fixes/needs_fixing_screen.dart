import 'package:flutter/material.dart';

import '../../models/geo_data_model.dart';
import '../../models/project_model.dart';
import '../../services/auto_sync_service.dart';
import '../../services/needs_fixing_source.dart';
import '../../services/storage_service.dart';
import '../../services/sync_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/needs_fixing.dart';
import '../../utils/record_title.dart';
import '../../widgets/common/template_parts.dart';
import '../project/edit_geo_data_screen.dart';
import '../../widgets/common/modal_parts.dart';

/// "Needs fixing" (tasks/spec-sync-needs-fixing.md): titik saya yang ditolak pemeriksa, ditolak
/// saat upload, atau tidak lolos form, dengan alasannya dan tombol Fix (buka editor). Setelah
/// diperbaiki, titik terkirim pada sync berikutnya dan keluar dari daftar.
class NeedsFixingScreen extends StatefulWidget {
  /// Untuk test; default [NeedsFixingSource.load].
  final Future<List<FixItem>> Function()? load;

  /// Untuk test; default [StorageService.getProjectById].
  final Future<Project?> Function(String projectId)? loadProject;

  /// Untuk test; default [StorageService.getGeoDataById] (record penuh, dengan koordinat).
  final Future<GeoData?> Function(String id)? loadRecord;

  /// Untuk test; default membuka [EditGeoDataScreen].
  final Future<void> Function(BuildContext context, GeoData record, Project project)? openFix;

  /// Untuk test; default [SyncService.sendDeletedPointAgain].
  final Future<SyncResult> Function(String id)? sendAgain;

  /// Untuk test; default [SyncService.discardDeletedPoint].
  final Future<void> Function(String id)? discard;

  /// Untuk test; default [AutoSyncService.pullChanges].
  final Future<void> Function()? pullChanges;

  const NeedsFixingScreen(
      {super.key,
      this.load,
      this.loadProject,
      this.loadRecord,
      this.openFix,
      this.sendAgain,
      this.discard,
      this.pullChanges});

  @override
  State<NeedsFixingScreen> createState() => _NeedsFixingScreenState();
}

class _NeedsFixingScreenState extends State<NeedsFixingScreen> {
  List<FixItem>? _items;
  final Map<String, Project?> _projects = {};

  @override
  void initState() {
    super.initState();
    AutoSyncService.instance.serverChanges.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    AutoSyncService.instance.serverChanges.removeListener(_reload);
    super.dispose();
  }

  /// Tarik ke bawah: tanyakan penolakan dan form terbaru ke server, lalu muat ulang.
  Future<void> _refresh() async {
    await (widget.pullChanges ?? () => AutoSyncService.instance.pullChanges(force: true))();
    await _reload();
  }

  Future<void> _reload() async {
    final items = await (widget.load ?? const NeedsFixingSource().load)();
    final loadProject = widget.loadProject ?? StorageService().getProjectById;
    for (final id in items.map((i) => i.record.projectId).toSet()) {
      _projects[id] = await loadProject(id);
    }
    if (mounted) setState(() => _items = items);
  }

  Future<void> _fix(FixItem item, Project project) async {
    // Daftar dimuat tanpa koordinat: ambil record penuh dulu.
    final record = await (widget.loadRecord ?? StorageService().getGeoDataById)(item.record.id);
    if (record == null || !mounted) return;
    final open = widget.openFix ??
        (context, record, project) => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => EditGeoDataScreen(geoData: record, project: project)),
            );
    await open(context, record, project);
    await _reload();
  }

  Future<void> _sendAgain(FixItem item) async {
    final result =
        await (widget.sendAgain ?? SyncService().sendDeletedPointAgain)(item.record.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result.success ? 'Point sent again.' : result.message)));
    await _reload();
  }

  Future<void> _discard(FixItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Discard your copy?'),
        content: const Text(
            'This removes the point and its photos from this phone. It cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await (widget.discard ?? SyncService().discardDeletedPoint)(item.record.id);
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(context, title: 'Needs fixing'),
      body: ContentWidth(child: items == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: items.isEmpty
                  ? const CustomScrollView(
                      physics: AlwaysScrollableScrollPhysics(),
                      slivers: [SliverFillRemaining(hasScrollBody: false, child: _Empty())])
                  : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: items.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        return Text(
                          'Points you collected that were rejected or do not pass the form. '
                          'Fix them, then sync.',
                          style: TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
                        );
                      }
                      final item = items[i - 1];
                      final project = _projects[item.record.projectId];
                      final deleted = item.reason == FixReason.deletedOnServer;
                      return _FixCard(
                        item: item,
                        project: project,
                        onFix: project == null || !item.canFix ? null : () => _fix(item, project),
                        onSendAgain: deleted ? () => _sendAgain(item) : null,
                        onDiscard: deleted ? () => _discard(item) : null,
                      );
                    },
                  ),
                )),
    );
  }
}

String _reasonLabel(FixReason r) => switch (r) {
      FixReason.deletedOnServer => 'Deleted on server',
      FixReason.rejected => 'Rejected',
      FixReason.uploadRejected => 'Upload rejected',
      FixReason.projectInactive => 'Project inactive',
      FixReason.oldForm => 'Old form',
      FixReason.invalid => 'Invalid',
    };

class _FixCard extends StatelessWidget {
  final FixItem item;
  final Project? project;
  final VoidCallback? onFix;
  final VoidCallback? onSendAgain;
  final VoidCallback? onDiscard;

  const _FixCard(
      {required this.item,
      required this.project,
      required this.onFix,
      this.onSendAgain,
      this.onDiscard});

  @override
  Widget build(BuildContext context) {
    final warn = item.reason == FixReason.oldForm;
    return TemplateCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  recordTitle(item.record, project),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 15.5, fontWeight: FontWeight.w700, color: AppTheme.textPrimary),
                ),
              ),
              const SizedBox(width: 8),
              StatusPill(
                label: _reasonLabel(item.reason),
                color: warn ? AppTheme.warningColor : AppTheme.errorColor,
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(project?.name ?? 'Project not on this phone',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          const SizedBox(height: 8),
          Text(item.message, style: TextStyle(fontSize: 14, color: AppTheme.textPrimary)),
          if (onSendAgain != null || onDiscard != null) ...[
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onDiscard != null)
                  OutlinedButton(
                    onPressed: onDiscard,
                    style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorText),
                    child: const Text('Discard my copy'),
                  ),
                if (onSendAgain != null)
                  FilledButton(onPressed: onSendAgain, child: const Text('Send again')),
              ],
            ),
          ],
          if (onFix != null) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton.icon(
                onPressed: onFix,
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('Fix'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.task_alt_rounded, size: 48, color: AppTheme.successText),
              const SizedBox(height: 12),
              Text('Nothing to fix',
                  style: TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
              const SizedBox(height: 4),
              Text('Rejected points show up here. Pull down to check the server.',
                  textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
            ],
          ),
        ),
      );
}
