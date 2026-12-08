import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/gnss/capability_panel.dart';
import '../../widgets/gnss/gnss_style.dart';
import '../../widgets/gnss/satellite_table.dart';
import '../../widgets/gnss/skyplot.dart';
import '../../widgets/gnss/snr_bars.dart';

/// Layar GNSS Status (SPEC.md §3.1b), setara layar status controller GPS
/// geodetik. Fase 1: Sky, Signal, Satellites, dan kemampuan HP di tab Base;
/// tab Solution dan koreksi lengkap di Fase 2.
class GnssStatusScreen extends StatefulWidget {
  /// Sumber snapshot (default: [RawGnssService.instance]). Untuk test.
  final Stream<GnssSnapshot>? snapshots;
  final Future<RawGnssCheck> Function()? onCheck;

  const GnssStatusScreen({super.key, this.snapshots, this.onCheck});

  @override
  State<GnssStatusScreen> createState() => _GnssStatusScreenState();
}

class _GnssStatusScreenState extends State<GnssStatusScreen> {
  StreamSubscription<GnssSnapshot>? _sub;
  GnssSnapshot _snap = GnssSnapshot.empty;
  String? _error;
  final Set<String> _filter = {};

  RawGnssService get _svc => RawGnssService.instance;

  @override
  void initState() {
    super.initState();
    final stream = widget.snapshots ?? _svc.satellites();
    _sub = stream.listen(
      (s) => setState(() {
        _snap = s;
        _error = null;
      }),
      onError: (Object e) => setState(() =>
          _error = e is RawGnssException ? e.message : 'GNSS data is unavailable.'),
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  List<GnssSatellite> get _shown => _snap.filtered(_filter);

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 5,
      initialIndex: 1,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'GNSS Status'),
        body: SafeArea(
          child: Column(
            children: [
              _header(),
              // Lima tab muat di 360 dp tanpa digulir.
              const TabBar(
                labelPadding: EdgeInsets.symmetric(horizontal: 2),
                labelStyle: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                unselectedLabelStyle: TextStyle(fontSize: 12),
                labelColor: AppTheme.primaryGreen,
                indicatorColor: AppTheme.primaryGreen,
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
                  _scroll([_solutionPlaceholder()]),
                  _scroll([Skyplot(satellites: _shown), const SizedBox(height: 8), _skyLegend()]),
                  _scroll([SnrBars(satellites: _shown)]),
                  _scroll([
                    ConstellationSummaryCard(snapshot: _snap),
                    const SizedBox(height: 12),
                    SatelliteTable(satellites: _shown),
                  ]),
                  _scroll([
                    CapabilityPanel(
                      onCheck: widget.onCheck ?? () => _svc.checkEligibility(),
                      initial: widget.onCheck == null ? _svc.lastCheck : null,
                    ),
                    const SizedBox(height: 12),
                    _note('Correction stream (NTRIP) and base details appear here '
                        'when Phone RTK runs.'),
                  ]),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _scroll(List<Widget> children) => ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: children,
      );

  Widget _header() {
    final systems = _snap.byConstellation().keys.toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_error!,
                  style: const TextStyle(color: AppTheme.errorColor, fontSize: 13)),
            ),
          Row(children: [
            _stat('Used', '${_snap.usedCount}'),
            _stat('Tracked', '${_snap.trackedCount}'),
            _stat('Dual-freq', '${_snap.dualFrequencyCount}'),
          ]),
          if (systems.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final sys in systems)
                  Padding(
                    padding: const EdgeInsets.only(right: 6, top: 6),
                    child: FilterChip(
                      label: Text(constellationLabel[sys] ?? sys,
                          style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      selected: _filter.contains(sys),
                      selectedColor: colorOfSystem(sys).withValues(alpha: 0.2),
                      onSelected: (on) => setState(
                          () => on ? _filter.add(sys) : _filter.remove(sys)),
                    ),
                  ),
              ]),
            ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
        child: Column(children: [
          Text(value,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          Text(label,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
        ]),
      );

  Widget _skyLegend() => Wrap(
        spacing: 12,
        runSpacing: 4,
        alignment: WrapAlignment.center,
        children: [
          const Text('● used   ○ not used',
              style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
          Text('— elevation mask ${defaultElevationMaskDeg.toStringAsFixed(0)}°',
              style: const TextStyle(fontSize: 11, color: AppTheme.warningColor)),
        ],
      );

  Widget _solutionPlaceholder() => _note(
      'Position, fix status, DOP and accuracy appear here when the '
      'Phone RTK provider is running.');

  Widget _note(String text) => TemplateGroupCard(
        padding: const EdgeInsets.all(16),
        child: Text(text,
            style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
      );
}
