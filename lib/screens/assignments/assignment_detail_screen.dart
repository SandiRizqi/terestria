import 'dart:async';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/assignment.dart';
import '../../models/geo_data_model.dart';
import '../../models/project_model.dart';
import '../../services/assignments/assignment_rules.dart';
import '../../services/assignments/assignment_source.dart';
import '../../services/assignments/assignment_store.dart';
import '../../services/assignments/assignment_sync.dart';
import '../../services/location_service_v2.dart';
import '../../services/storage_service.dart';
import '../../services/sync_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/relative_time.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/modal_parts.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/map/tools/measure_math.dart';
import '../../widgets/tracking/active_tracking_panel.dart' show formatDistance;
import '../data_collection/data_collection_screen.dart';
import '../navigation/navigation_screen.dart';
import '../project/project_detail_screen.dart';
import 'assignments_screen.dart' show refreshMessage;
import 'widgets/assignment_parts.dart';
import 'widgets/target_map.dart';
import 'widgets/target_sheet.dart';

enum TargetFilter { all, todo, waiting, rejected, done }

bool matchesFilter(TargetFilter filter, AssignmentTarget t) => switch (filter) {
      TargetFilter.all => true,
      TargetFilter.todo => t.status == TargetStatus.todo && !t.cancelled,
      TargetFilter.waiting =>
        t.status == TargetStatus.sending || t.status == TargetStatus.submitted,
      TargetFilter.rejected => t.status == TargetStatus.rejected,
      TargetFilter.done =>
        t.status == TargetStatus.approved || t.status == TargetStatus.reportedElsewhere,
    };

/// Posisi HP selama layar terbuka; tanpa izin lokasi berakhir dengan galat.
Stream<GeoPoint> _phoneLocations() async* {
  final service = LocationServiceV2();
  if (!await service.checkAndRequestPermission(requestBackground: false)) {
    throw StateError('Location permission not granted');
  }
  await service.initialize();
  await service.loadLocationSettings();
  await service.startForegroundTracking();
  final first = await service.getCurrentLocation();
  if (first != null) yield first;
  yield* service.getActiveLocationStream();
}

/// Satu tugas: peta dan daftar targetnya.
class AssignmentDetailScreen extends StatefulWidget {
  const AssignmentDetailScreen(
      {super.key,
      required this.assignmentId,
      this.source = const AssignmentSource(),
      this.refresh,
      this.changes,
      this.locations = _phoneLocations,
      this.mapBuilder,
      this.loadProject,
      this.recordScreen,
      this.now = DateTime.now});

  final String assignmentId;
  final AssignmentSource source;

  /// Untuk test; default [AssignmentSync.refresh].
  final Future<AssignmentRefresh> Function()? refresh;

  /// Untuk test; default [AssignmentStore.changes].
  final ValueNotifier<int>? changes;
  final Stream<GeoPoint> Function() locations;

  /// Untuk test; default [TargetMap].
  final Widget Function(List<AssignmentTarget> targets, ValueChanged<AssignmentTarget> onTap)?
      mapBuilder;

  /// Untuk test; default project di HP, atau diunduh.
  final Future<Project?> Function(Assignment assignment)? loadProject;

  /// Untuk test; default [DataCollectionScreen].
  final Widget Function(Project project, RecordTarget target)? recordScreen;
  final DateTime Function() now;

  @override
  State<AssignmentDetailScreen> createState() => _AssignmentDetailScreenState();
}

class _AssignmentDetailScreenState extends State<AssignmentDetailScreen> {
  late final _changes = widget.changes ?? AssignmentStore.instance.changes;
  final _search = TextEditingController();
  StreamSubscription<GeoPoint>? _locationSub;
  AssignmentView? _view;
  DateTime? _fetchedAt;
  bool _loaded = false;
  GeoPoint? _location;

  /// Izin ditolak atau GPS gagal: posisi tidak akan datang, jadi jangan menyuruh menunggu.
  bool _locationOff = false;

  /// Posisi saat daftar terakhir diurutkan, supaya baris tidak melompat setiap posisi berubah.
  GeoPoint? _sortedFrom;
  bool _map = true;
  bool _nearestFirst = true;
  TargetFilter _filter = TargetFilter.all;

  @override
  void initState() {
    super.initState();
    _changes.addListener(_load);
    _load();
    _refresh(quiet: true);
    _locationSub = widget.locations().listen(_onLocation, onError: (Object e) {
      logWarn('Location for assignment failed: $e', tag: 'ASSIGNMENT');
      if (mounted) setState(() => _locationOff = true);
    });
  }

  @override
  void dispose() {
    _changes.removeListener(_load);
    _locationSub?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onLocation(GeoPoint p) {
    if (!mounted) return;
    setState(() {
      _location = p;
      _locationOff = false;
      final from = _sortedFrom;
      if (from == null ||
          haversineMeters(from.latitude, from.longitude, p.latitude, p.longitude) > 15) {
        _sortedFrom = p;
      }
    });
  }

  Future<void> _load() async {
    final view = await widget.source.byId(widget.assignmentId);
    final fetchedAt = await widget.source.fetchedAt();
    if (!mounted) return;
    setState(() {
      _view = view;
      _fetchedAt = fetchedAt;
      _loaded = true;
    });
  }

  Future<void> _refresh({bool quiet = false}) async {
    final result = await (widget.refresh ?? AssignmentSync.instance.refresh)();
    await _load();
    final message = refreshMessage(result);
    if (message != null && !quiet && mounted) showInfoFeedback(context, message, warning: true);
  }

  List<AssignmentTarget> _shown(List<AssignmentTarget> targets) {
    final query = _search.text.trim().toLowerCase();
    final shown = [
      for (final t in targets)
        if (matchesFilter(_filter, t) &&
            (query.isEmpty ||
                t.code.toLowerCase().contains(query) ||
                t.label.toLowerCase().contains(query)))
          t,
    ];
    final from = _nearestFirst ? _sortedFrom : null;
    final distances = {for (final t in shown) t.id: distanceTo(t, from) ?? double.infinity};
    return shown
      ..sort((a, b) {
        final order = distances[a.id]!.compareTo(distances[b.id]!);
        return order != 0 ? order : compareCodes(a.code, b.code);
      });
  }

  Future<Project?> _project(Assignment a) async {
    final project = await StorageService().getProjectById(a.projectId) ??
        await SyncService().refreshProjectFromServer(a.projectId);
    if (project == null && mounted) {
      showInfoFeedback(context,
          'The form of this assignment is not on this phone yet. Connect to the internet and try again.',
          warning: true);
    }
    return project;
  }

  Future<void> _push(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    await _load();
  }

  Future<void> _openTarget(AssignmentTarget t) async {
    final view = _view;
    if (view == null) return;
    final action = await showTargetSheet(context,
        target: t,
        username: view.username,
        distance: distanceTo(t, _location),
        locationOff: _locationOff,
        block: recordBlock(view.assignment, t, view.username, widget.now()),
        hasRecord: view.myRecords.containsKey(t.id));
    if (!mounted || action == null) return;
    switch (action) {
      case TargetAction.navigate:
        await _push(NavigationScreen(destination: LatLng(t.latitude!, t.longitude!)));
      case TargetAction.record:
        await _record(t.id);
      case TargetAction.openRecord:
        final project = await _project(view.assignment);
        if (project == null || !mounted) return;
        await _push(ProjectDetailScreen(project: project, openRecordId: view.myRecords[t.id]));
    }
  }

  /// Status diperiksa lagi dari isi HP terbaru: tugas bisa ditutup, atau target dikerjakan rekan,
  /// sejak info target dibuka.
  Future<void> _record(String targetId) async {
    await _load();
    final view = _view;
    final t = view?.targets.where((t) => t.id == targetId).firstOrNull;
    if (!mounted) return;
    if (view == null || t == null) {
      showInfoFeedback(context, 'This target is no longer in the assignment.', warning: true);
      return;
    }
    final block = recordBlock(view.assignment, t, view.username, widget.now());
    if (block != null) {
      showInfoFeedback(context, block, warning: true);
      return;
    }
    final warning = recordAgainWarning(t, view.username);
    if (warning != null) {
      final again = await showDialog<bool>(
        context: context,
        builder: (context) => AppAlertDialog(
          title: Text('Record ${t.code} again?'),
          content: Text(warning),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            TextButton(
                onPressed: () => Navigator.pop(context, true), child: const Text('Record again')),
          ],
        ),
      );
      if (again != true || !mounted) return;
    }
    final project = await (widget.loadProject ?? _project)(view.assignment);
    if (project == null || !mounted) return;
    final target = RecordTarget(t, view.assignment.codeField,
        maxDistance: view.assignment.maxDistance);
    await _push(widget.recordScreen?.call(project, target) ??
        DataCollectionScreen(project: project, target: target));
  }

  Future<void> _openRecords() async {
    final project = await _project(_view!.assignment);
    if (project != null && mounted) await _push(ProjectDetailScreen(project: project));
  }

  Map<TargetFilter, String> _filters(List<AssignmentTarget> targets) {
    int count(TargetFilter f) => targets.where((t) => matchesFilter(f, t)).length;
    return {
      TargetFilter.all: 'All ${targets.length}',
      TargetFilter.todo: 'To do ${count(TargetFilter.todo)}',
      TargetFilter.rejected: 'Rejected ${count(TargetFilter.rejected)}',
      TargetFilter.waiting: 'Waiting ${count(TargetFilter.waiting)}',
      TargetFilter.done: 'Done ${count(TargetFilter.done)}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final view = _view;
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      // Peta tidak ikut mengecil saat papan ketik pencarian terbuka.
      resizeToAvoidBottomInset: !_map,
      appBar: templateAppBar(context,
          title: view?.assignment.name ?? 'Assignment',
          actions: [
            if (view != null) ...[
              TileIconButton(
                  icon: _map ? Icons.view_list_rounded : Icons.map_rounded,
                  tooltip: _map ? 'Show list' : 'Show map',
                  onPressed: () => setState(() => _map = !_map)),
              const SizedBox(width: 8),
              TileIconButton(
                  icon: Icons.folder_open_rounded,
                  tooltip: 'Recorded data',
                  onPressed: _openRecords),
              const SizedBox(width: 16),
            ],
          ]),
      body: view != null
          ? _content(view)
          : _loaded
              ? ListView(children: const [
                  AssignmentEmpty(
                      title: 'You are no longer in this assignment',
                      text: 'Points you already recorded are still in Projects and will be sent.'),
                ])
              : const Center(child: CircularProgressIndicator()),
    );
  }

  Widget _content(AssignmentView view) {
    final shown = _shown(view.targets);
    final block = assignmentBlock(view.assignment, widget.now());
    return Column(
      children: [
        if (block != null)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: AppTheme.warningSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(block,
                style: TextStyle(fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
          child: TemplateSearchField(
              controller: _search,
              hintText: 'Search target ID',
              onChanged: (_) => setState(() {}),
              onClear: () => setState(() {})),
        ),
        AssignmentChips<TargetFilter>(
            options: _filters(view.targets),
            selected: _filter,
            onSelected: (f) => setState(() => _filter = f)),
        if (_map && _mapNote(shown) != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(_mapNote(shown)!,
                style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
          ),
        const SizedBox(height: 6),
        Expanded(
          child: _map
              ? widget.mapBuilder?.call(shown, _openTarget) ??
                  TargetMap(targets: shown, location: _location, onTap: _openTarget)
              : ContentWidth(child: _list(view, shown)),
        ),
      ],
    );
  }

  /// Peta kosong atau tidak lengkap harus menyebut sebabnya; di daftar semuanya terlihat.
  static String? _mapNote(List<AssignmentTarget> shown) {
    if (shown.isEmpty) return 'No targets found.';
    final unplaced = shown.where((t) => !t.hasPosition).length;
    return switch (unplaced) {
      0 => null,
      1 => '1 target has no location. Open the list to see it.',
      _ => '$unplaced targets have no location. Open the list to see them.',
    };
  }

  Widget _list(AssignmentView view, List<AssignmentTarget> shown) => RefreshIndicator(
        onRefresh: _refresh,
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
          itemCount: shown.length + 1 + (shown.isEmpty ? 1 : 0),
          itemBuilder: (context, i) {
            if (i == 0) return _summary(view);
            if (shown.isEmpty) {
              return AssignmentEmpty(
                  title: view.targets.isEmpty ? 'No targets on this phone yet' : 'No targets found',
                  text: view.targets.isEmpty ? 'Pull down to download them.' : null);
            }
            final t = shown[i - 1];
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _TargetTile(t,
                  distance: distanceTo(t, _location),
                  dimmed: recordBlock(view.assignment, t, view.username, widget.now()) != null,
                  onTap: () => _openTarget(t)),
            );
          },
        ),
      );

  Widget _summary(AssignmentView view) {
    final a = view.assignment;
    final where = [a.companyName, a.contextLabel].where((s) => s.isNotEmpty).join(' · ');
    final muted = TextStyle(fontSize: 13, color: AppTheme.textSecondary);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TemplateCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(child: Text(where, style: muted)),
                  AssignmentPill(a, now: widget.now()),
                ]),
                const SizedBox(height: 8),
                AssignmentProgress(view.progress, dueOn: a.dueOn),
                if (a.instructions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(a.instructions, style: TextStyle(color: AppTheme.textPrimary)),
                ],
                if (_fetchedAt != null) ...[
                  const SizedBox(height: 8),
                  Text('Updated ${relativeTime(_fetchedAt!, widget.now())}', style: muted),
                ],
              ],
            ),
          ),
          TextButton.icon(
            onPressed: () => setState(() => _nearestFirst = !_nearestFirst),
            icon: const Icon(Icons.swap_vert_rounded, size: 20),
            label: Text(!_nearestFirst
                ? 'Sorted by ID'
                : _sortedFrom == null
                    ? _locationOff
                        ? 'Sorted by ID, location is off'
                        : 'Sorted by ID until GPS is ready'
                    : 'Nearest first'),
          ),
        ],
      ),
    );
  }
}

class _TargetTile extends StatelessWidget {
  const _TargetTile(this.target,
      {required this.distance, required this.dimmed, required this.onTap});

  final AssignmentTarget target;
  final double? distance;

  /// Tidak bisa direkam oleh user ini.
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => TemplateCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Opacity(opacity: dimmed ? 0.5 : 1, child: TargetDot(target, size: 34)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(target.code,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: dimmed ? AppTheme.textSecondary : AppTheme.textPrimary)),
                  Text(
                      [
                        targetLook(target).label,
                        if (target.assigneeName != null) target.assigneeName!,
                      ].join(' · '),
                      style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                ],
              ),
            ),
            if (distance != null) ...[
              const SizedBox(width: 8),
              Text(formatDistance(distance!),
                  style: TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            ],
          ],
        ),
      );
}
