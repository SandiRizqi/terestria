// Token AppTheme akan menjadi getter yang ikut mode gelap (tasks/todo-locimap-port.md D2), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/form_field_model.dart';

import '../../services/compass/compass_controller.dart';
import '../../services/compass/compass_prefs.dart';
import '../../services/compass/compass_state.dart';
import '../../services/compass/compass_target.dart';
import '../../services/compass/tilt.dart';
import '../../services/storage_service.dart';
import '../../utils/coordinate_formats.dart';
import '../../services/settings_service.dart';
import '../../theme/app_theme.dart';
import 'compass_dial.dart';
import 'compass_readouts.dart';
import 'compass_status_banner.dart';
import 'azimuth_lock_bar.dart';
import 'clinometer_view.dart';
import 'target_picker.dart';

/// Form record yang sedang dikumpulkan, untuk "Use in form".
class CompassFormTarget {
  const CompassFormTarget({required this.projectId, required this.fields, required this.onValue});

  final String projectId;
  final List<FormFieldModel> fields;

  /// Menulis nilai ke isian draft koleksi.
  final void Function(FormFieldModel field, Object value) onValue;
}

/// Isi kompas bersama untuk layar menu dan sheet peta (tasks/plan-locimap-port.md P1). Sensor hanya
/// didengarkan selama panel tampil dan app di depan (P2).
class CompassPanel extends StatefulWidget {
  const CompassPanel({
    super.key,
    required this.controller,
    this.clock = DateTime.now,
    this.scrollController,
    this.header,
    this.onPickRecord,
    this.recordExists,
    this.form,
  });

  /// Project yang sedang dikumpulkan (sheet layar koleksi): "Use in form" tersedia (spec K5).
  final CompassFormTarget? form;

  /// Sheet di layar koleksi: menutup sheet dan meminta user mengetuk record di peta (K4).
  final VoidCallback? onPickRecord;

  /// Untuk test; default mencari record di database HP.
  final Future<bool> Function(String id)? recordExists;

  final CompassController controller;
  final DateTime Function() clock;

  /// Dari [DraggableScrollableSheet] saat panel dipakai di sheet peta.
  final ScrollController? scrollController;

  /// Di atas isi (handle sheet).
  final Widget? header;

  @override
  State<CompassPanel> createState() => _CompassPanelState();
}

class _CompassPanelState extends State<CompassPanel> with WidgetsBindingObserver {
  CompassController get _c => widget.controller;
  CoordinateStyle _style = CoordinateStyle.decimal;
  LockedReading? _locked;
  LockedTilt? _lockedTilt;

  /// Tab Tilt (K6).
  bool _tilt = false;
  double _tiltZero = 0;

  Tilt? _currentTilt(CompassState s) =>
      s.gravity == null ? null : Tilt.fromGravity(s.gravity!, zeroOffset: _tiltZero);

  /// Nol baru dari kemiringan mentah saat ini; null = hapus offset.
  void _setTiltZero(CompassState? s) {
    final raw = s?.gravity == null ? null : Tilt.fromGravity(s!.gravity!);
    setState(() => _tiltZero = raw?.angle ?? 0);
    CompassPrefs.setTiltZero(_tiltZero);
  }

  void _lock() => setState(() => _locked = LockedReading.from(_c.state, widget.clock()));

  Future<void> _copy([LockedValue? value]) async {
    final LockedValue? l = value ?? _locked;
    if (l == null) return;
    await Clipboard.setData(ClipboardData(text: l.text));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Copied')));
    }
  }

  Future<void> _useInForm([LockedValue? value]) async {
    final form = widget.form;
    final LockedValue? l = value ?? _locked;
    if (form == null || l == null) return;
    final fields = form.fields.where(canHoldAzimuth).toList();
    final last = await CompassPrefs.azimuthField(form.projectId);
    if (!mounted) return;
    final field = await showAzimuthFieldPicker(context, fields: fields, last: last);
    if (field == null || !mounted) return;
    CompassPrefs.setAzimuthField(form.projectId, field.label);
    form.onValue(field, formValueFor(field.type, l));
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text('Saved to "${field.label}"')));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _c.start();
    CompassPrefs.style().then((s) {
      if (mounted) setState(() => _style = s);
    });
    CompassPrefs.north().then((n) {
      if (mounted) _c.setNorth(n);
    });
    CompassPrefs.tiltZero().then((z) {
      if (mounted) setState(() => _tiltZero = z);
    });
    CompassTargetStore.current.addListener(_onTarget);
    _checkTargetRecord();
  }

  void _onTarget() {
    if (mounted) setState(() {});
  }

  /// Tujuan dari record yang sudah terhapus dibersihkan dengan pesan (spec K4).
  Future<void> _checkTargetRecord() async {
    final id = CompassTargetStore.current.value?.recordId;
    if (id == null) return;
    var exists = true;
    try {
      exists = await (widget.recordExists ?? _recordInDb)(id);
    } catch (_) {}
    if (exists || !mounted || CompassTargetStore.current.value?.recordId != id) return;
    CompassTargetStore.current.value = null;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(const SnackBar(content: Text('The target record was deleted. Target cleared.')));
  }

  static Future<bool> _recordInDb(String id) async => await StorageService().getGeoDataById(id) != null;

  Future<void> _setTarget() async {
    final source = await showTargetSourceSheet(context, canPickRecord: widget.onPickRecord != null);
    if (!mounted || source == null) return;
    if (source == 'record') {
      Navigator.of(context).pop();
      widget.onPickRecord!();
      return;
    }
    final target = await showTargetCoordinateDialog(context);
    if (target != null) CompassTargetStore.current.value = target;
  }

  void _toggleNorth() {
    final next = _c.state.north == NorthReference.trueNorth ? NorthReference.magnetic : NorthReference.trueNorth;
    _c.setNorth(next);
    CompassPrefs.setNorth(next);
  }

  void _nextStyle() {
    setState(() => _style = nextStyle(_style));
    CompassPrefs.setStyle(_style);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _c.start();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _c.stop();
    }
  }

  @override
  void dispose() {
    CompassTargetStore.current.removeListener(_onTarget);
    WidgetsBinding.instance.removeObserver(this);
    _c.stop();
    super.dispose();
  }

  static String northLabel(NorthReference? r) => switch (r) {
        NorthReference.trueNorth => 'True north',
        NorthReference.magnetic => 'Magnetic north',
        null => 'No compass reading',
      };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final s = _c.state;
        final p = s.position;
        final target = CompassTargetStore.current.value;
        final age = p?.age(widget.clock());
        return ListView(
          controller: widget.scrollController,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (widget.header != null) widget.header!,
            CoordinateHeader(
              lines: p == null ? const [] : formatCoordinate(p.latitude, p.longitude, _style),
              source: p?.source,
              onTap: _nextStyle,
              note: s.positionProblem ??
                  (age != null && age > const Duration(seconds: 10) ? 'Last fix ${_ageText(age)} ago' : null),
            ),
            CompassStatusBanner(
                status: _tilt ? CompassStatus.ok : s.status, mockedLocation: p?.isMocked ?? false),
            if (s.hasAccelerometer)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, label: Text('Compass'), icon: Icon(Icons.explore_outlined)),
                    ButtonSegment(value: true, label: Text('Tilt'), icon: Icon(Icons.straighten_rounded)),
                  ],
                  selected: {_tilt},
                  onSelectionChanged: (v) => setState(() => _tilt = v.first),
                ),
              ),
            if (_tilt && s.hasAccelerometer) ...[
              ClinometerView(
                gravity: s.gravity,
                zeroOffset: _tiltZero,
                onSetZero: () => _setTiltZero(s),
                onResetZero: () => _setTiltZero(null),
              ),
              AzimuthLockBar(
                lockLabel: 'Lock tilt',
                locked: _lockedTilt,
                canLock: _currentTilt(s) != null,
                onLock: () => setState(() {
                  final t = _currentTilt(s)!;
                  _lockedTilt = LockedTilt(t.text, t.angle);
                }),
                onUnlock: () => setState(() => _lockedTilt = null),
                onCopy: () => _copy(_lockedTilt),
                onUseInForm: widget.form == null ? null : () => _useInForm(_lockedTilt),
              ),
            ] else ...[
              if (s.status == CompassStatus.unavailable)
                const _Notice(text: 'This phone has no compass sensor')
              else ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                  child: CompassDial(
                    azimuth: s.azimuth,
                    label: northLabel(s.azimuthReference),
                    target: target == null ? null : targetBearing(s, target),
                  ),
                ),
                NorthToggle(state: s, onTap: _toggleNorth),
                const SizedBox(height: 12),
                AzimuthLockBar(
                  locked: _locked,
                  canLock: s.azimuth != null,
                  onLock: _lock,
                  onUnlock: () => setState(() => _locked = null),
                  onCopy: _copy,
                  onUseInForm: widget.form == null ? null : _useInForm,
                ),
                const SizedBox(height: 8),
                TargetCard(
                  state: s,
                  target: target,
                  settings: SettingsService().settings,
                  onSet: _setTarget,
                  onClear: () => CompassTargetStore.current.value = null,
                ),
              ],
            ],
            const SizedBox(height: 12),
            CompassReadouts(
                state: s, lengthUnit: SettingsService().settings.lengthUnit, clock: widget.clock),
          ],
        );
      },
    );
  }
}

String _ageText(Duration d) =>
    d.inMinutes >= 1 ? '${d.inMinutes} min' : '${d.inSeconds} s';

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppTheme.warningSoft, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(color: AppTheme.warningColor, fontWeight: FontWeight.w600)),
      );
}

/// Pilihan utara sejati / magnetik (spec K3). Utara sejati butuh deklinasi dari posisi GPS.
class NorthToggle extends StatelessWidget {
  const NorthToggle({super.key, required this.state, required this.onTap});

  final CompassState state;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final wantsTrue = state.north == NorthReference.trueNorth;
    // Pilihan belum bisa dihitung (deklinasi butuh posisi): dial memakai acuan lain sementara.
    final waiting = state.azimuth != null && state.azimuthReference != state.north;
    return Column(children: [
      Center(
        child: OutlinedButton.icon(
          onPressed: onTap,
          icon: const Icon(Icons.swap_horiz_rounded, size: 18),
          label: Text(wantsTrue ? 'True north' : 'Magnetic north'),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 44)),
        ),
      ),
      if (waiting)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('${wantsTrue ? 'True' : 'Magnetic'} north needs a GPS fix', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
        ),
    ]);
  }
}
