import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../services/gps/raw_gnss_recordings.dart';
import '../../services/gps/phone_rtk_controller.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../services/gps/rtk_solution.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/gnss/capability_panel.dart';
import '../../widgets/gnss/gnss_style.dart';
import '../../widgets/gnss/rtk_panels.dart';
import '../../widgets/gnss/satellite_table.dart';
import '../../widgets/gnss/skyplot.dart';
import '../../widgets/gnss/snr_bars.dart';
import 'raw_gnss_recordings_screen.dart';

/// Layar GNSS Status (SPEC.md §3.1b), setara layar status controller GPS
/// geodetik: Solution, Sky, Signal, Satellites, dan Base (koreksi NTRIP +
/// kemampuan HP).
class GnssStatusScreen extends StatefulWidget {
  /// Sumber snapshot (default: [RawGnssService.instance]). Untuk test.
  final Stream<GnssSnapshot>? snapshots;
  final Future<RawGnssCheck> Function()? onCheck;
  final RawGnssRecordings? recordings;

  /// Status Phone RTK (default: [PhoneRtkController.instance]). Untuk test.
  final ValueListenable<PhoneRtkStatus>? rtkStatus;

  const GnssStatusScreen(
      {super.key,
      this.snapshots,
      this.onCheck,
      this.recordings,
      this.rtkStatus});

  @override
  State<GnssStatusScreen> createState() => _GnssStatusScreenState();
}

class _GnssStatusScreenState extends State<GnssStatusScreen> {
  StreamSubscription<GnssSnapshot>? _sub;
  GnssSnapshot _snap = GnssSnapshot.empty;
  String? _error;
  final Set<String> _filter = {};

  RawGnssRecordingStatus _rec = RawGnssRecordingStatus.idle;
  Timer? _recPoll;
  bool _recBusy = false;

  late final ValueListenable<PhoneRtkStatus> _rtk =
      widget.rtkStatus ?? PhoneRtkController.instance.status;
  final FixRatio _fixRatio = FixRatio();
  RtkSolution? _countedSol;

  void _onRtk() {
    final s = _rtk.value.last;
    if (s != null && !identical(s, _countedSol)) {
      _countedSol = s;
      _fixRatio.add(s);
    }
    if (mounted) setState(() {});
  }

  RawGnssService get _svc => RawGnssService.instance;
  RawGnssRecordings get _recordings =>
      widget.recordings ?? RawGnssRecordings.instance;

  @override
  void initState() {
    super.initState();
    final stream = widget.snapshots ?? _svc.satellites();
    _sub = stream.listen(
      (s) => setState(() {
        _snap = s;
        _error = null;
      }),
      onError: (Object e) => setState(() => _error =
          e is RawGnssException ? e.message : 'GNSS data is unavailable.'),
    );
    _refreshRecording();
    _rtk.addListener(_onRtk);
  }

  @override
  void dispose() {
    _rtk.removeListener(_onRtk);
    _sub?.cancel();
    _recPoll?.cancel();
    super.dispose();
  }

  /// Status rekaman: dipoll 1 s selama merekam (jumlah epoch bertambah).
  Future<void> _refreshRecording() async {
    try {
      final st = await _recordings.status();
      if (!mounted) return;
      setState(() => _rec = st);
      _recPoll?.cancel();
      _recPoll = st.recording
          ? Timer(const Duration(seconds: 1), _refreshRecording)
          : null;
    } on RawGnssException {
      // Plugin belum tersedia (mis. build lama) — tombol rekam tetap ada.
    }
  }

  Future<void> _toggleRecording() async {
    setState(() => _recBusy = true);
    try {
      if (_rec.recording) {
        final s = await _recordings.stop();
        if (mounted && s != null) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text('Saved ${s.id} (${s.epochs ?? 0} epochs).')));
        }
      } else {
        await _recordings.start();
      }
    } on RawGnssException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _recBusy = false);
      await _refreshRecording();
    }
  }

  List<GnssSatellite> get _shown => _snap.filtered(_filter);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      initialIndex: 1,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'GNSS Status', actions: [
          TileIconButton(
            icon: Icons.folder_open_outlined,
            tooltip: 'Recordings',
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                builder: (_) =>
                    RawGnssRecordingsScreen(recordings: _recordings))),
          ),
          const SizedBox(width: 8),
          TileIconButton(
            icon: _rec.recording
                ? Icons.stop_circle_outlined
                : Icons.fiber_manual_record,
            tooltip:
                _rec.recording ? 'Stop recording' : 'Record raw GNSS (RINEX)',
            onPressed: _recBusy ? null : _toggleRecording,
          ),
          const SizedBox(width: 16),
        ]),
        body: ContentWidth(child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _header(),
              // Lima tab muat di 360 dp tanpa digulir.
              TabBar(
                labelPadding: EdgeInsets.symmetric(horizontal: 2),
                labelStyle:
                    TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                unselectedLabelStyle: TextStyle(fontSize: 12),
                labelColor: AppTheme.primaryText,
                indicatorColor: AppTheme.primaryText,
                tabs: [
                  Tab(text: 'Solution'),
                  Tab(text: 'Sky'),
                  Tab(text: 'Signal'),
                  Tab(text: 'Satellites'),
                  Tab(text: 'Base'),
                ],
              ),
              Expanded(
                child: TabBarView(children: [
                  _scroll([
                    RtkSolutionPanel(
                        solution: _rtk.value.last,
                        fixPercent: _fixRatio.percent),
                  ]),
                  _skyTab(),
                  _scroll([SnrBars(satellites: _shown)]),
                  _scroll([
                    ConstellationSummaryCard(snapshot: _snap),
                    const SizedBox(height: 12),
                    SatelliteTable(satellites: _shown),
                  ]),
                  _baseTab(),
                ]),
              ),
            ],
          ),
        )),
      ),
    );
  }

  /// Skyplot sebesar ruang yang ada; ringkasan konstelasi mengisi sisa
  /// layar. Lebar/landscape: skyplot kiri, ringkasan kanan.
  Widget _skyTab() => LayoutBuilder(builder: (context, c) {
        const pad = 16.0;
        final wide =
            c.maxWidth >= gnssTwoColumnWidth || c.maxWidth > c.maxHeight;
        final summary = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _skyLegend(),
            const SizedBox(height: 12),
            ConstellationSummaryCard(snapshot: _snap),
          ],
        );
        if (wide) {
          final plot = (c.maxHeight - 2 * pad).clamp(160.0, c.maxWidth * 0.55);
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
                pad, pad, pad, pad + MediaQuery.paddingOf(context).bottom),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: plot, child: Skyplot(satellites: _shown)),
                const SizedBox(width: pad),
                Expanded(child: summary),
              ],
            ),
          );
        }
        // Portrait: skyplot tidak lebih dari ~60 % tinggi tab.
        final plot = (c.maxWidth - 2 * pad).clamp(160.0, c.maxHeight * 0.6);
        return ListView(
          padding: EdgeInsets.fromLTRB(
              pad, 12, pad, 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            Center(
                child:
                    SizedBox(width: plot, child: Skyplot(satellites: _shown))),
            const SizedBox(height: 12),
            summary,
          ],
        );
      });

  /// Tab Base: kemampuan HP lebih dulu selama Phone RTK belum jalan.
  Widget _baseTab() {
    final running = _rtk.value.state == PhoneRtkState.running;
    final corrections = RtkCorrectionsPanel(
      solution: _rtk.value.last,
      mountpoint: _rtk.value.mountpoint?.mountpoint.name,
      noCorrections: _rtk.value.needsAccount ||
          (running && _rtk.value.noCorrections),
      streamingFor: _rtk.value.streamingFor(DateTime.now()),
    );
    final capability = CapabilityPanel(
      onCheck: widget.onCheck ?? () => _svc.checkEligibility(),
      initial: widget.onCheck == null ? _svc.lastCheck : null,
    );
    return _scroll([
      ResponsiveCards(
          children:
              running ? [corrections, capability] : [capability, corrections]),
    ]);
  }

  Widget _scroll(List<Widget> children) => ListView(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: children,
      );

  Widget _header() {
    final systems = _snap.byConstellation().keys.toList();
    // Layar pendek (landscape): statistik + chip dalam satu baris.
    final compact = MediaQuery.sizeOf(context).height < 500;
    final chips = [
      for (final sys in systems)
        Padding(
          padding: EdgeInsets.only(right: 6, top: compact ? 0 : 6),
          child: FilterChip(
            label: Text(constellationLabel[sys] ?? sys,
                style: const TextStyle(fontSize: 12)),
            visualDensity: VisualDensity.compact,
            selected: _filter.contains(sys),
            selectedColor: colorOfSystem(sys).withValues(alpha: 0.2),
            onSelected: (on) =>
                setState(() => on ? _filter.add(sys) : _filter.remove(sys)),
          ),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_rec.recording)
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: AppTheme.errorColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                Icon(Icons.fiber_manual_record,
                    size: 14, color: AppTheme.errorText),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Recording ${_rec.sessionId ?? ''} · ${_rec.epochs} epochs'
                    '${_rec.startedAt == null ? '' : ' · ${_elapsed(_rec.startedAt!)}'}',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
              ]),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!,
                  style: TextStyle(
                      color: AppTheme.errorText, fontSize: 13)),
            ),
          if (compact)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                Text(
                  'Used ${_snap.usedCount} · Tracked ${_snap.trackedCount} · '
                  'Dual-freq ${_snap.dualFrequencyCount}',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 12),
                ...chips,
              ]),
            )
          else ...[
            Row(children: [
              _stat('Used', '${_snap.usedCount}'),
              _stat('Tracked', '${_snap.trackedCount}'),
              _stat('Dual-freq', '${_snap.dualFrequencyCount}'),
            ]),
            if (systems.isNotEmpty)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: chips),
              ),
          ],
        ],
      ),
    );
  }

  static String _elapsed(DateTime from) {
    final d = DateTime.now().difference(from);
    final m = d.inMinutes, sec = d.inSeconds % 60;
    return '${m}m ${sec.toString().padLeft(2, '0')}s';
  }

  Widget _stat(String label, String value) => Expanded(
        child: Column(children: [
          Text(value,
              style:
                  const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label,
              style:
                  TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
        ]),
      );

  Widget _skyLegend() => Wrap(
        spacing: 12,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        children: [
          Text('● used   ○ not used',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          Text(
              ', elevation mask ${defaultElevationMaskDeg.toStringAsFixed(0)}°',
              style:
                  TextStyle(fontSize: 11, color: AppTheme.warningText)),
        ],
      );
}
