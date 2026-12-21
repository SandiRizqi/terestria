// Token AppTheme adalah getter yang ikut mode gelap (tasks/spec-locimap-port.md P3), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/settings/app_settings.dart';
import '../../services/compass/compass_state.dart';
import '../../services/compass/compass_target.dart';
import '../../theme/app_theme.dart';
import '../../utils/angles.dart';
import 'compass_readouts.dart' show naText;
import '../common/modal_parts.dart';

/// Azimuth tujuan dalam acuan yang sedang tampil di dial; null bila tidak bisa dihitung.
double? targetBearing(CompassState s, CompassTarget target) {
  final p = s.position;
  final ref = s.azimuthReference;
  if (p == null || ref == null) return null;
  final bearingTrue = targetFrom(LatLng(p.latitude, p.longitude), target).bearingTrue;
  if (ref == NorthReference.trueNorth) return bearingTrue;
  final d = s.declination;
  return d == null ? null : normalize360(bearingTrue - d);
}

/// Kartu tujuan di bawah dial (spec K4), atau tombol "Set target".
class TargetCard extends StatelessWidget {
  const TargetCard({
    super.key,
    required this.state,
    required this.target,
    required this.settings,
    required this.onSet,
    required this.onClear,
  });

  final CompassState state;
  final CompassTarget? target;
  final AppSettings settings;
  final VoidCallback onSet;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = target;
    if (t == null) {
      return Center(
        child: TextButton.icon(
          onPressed: onSet,
          icon: const Icon(Icons.flag_outlined),
          label: const Text('Set target'),
          style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
        ),
      );
    }
    final p = state.position;
    final info = p == null ? null : targetFrom(LatLng(p.latitude, p.longitude), t);
    final bearing = targetBearing(state, t);
    final azimuth = state.azimuth;
    final turn = (bearing == null || azimuth == null) ? null : turnText(azimuth, bearing);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(color: AppTheme.warningSoft, borderRadius: BorderRadius.circular(14)),
      child: Row(children: [
        Icon(Icons.flag_rounded, color: AppTheme.warningText),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(t.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
            Text(
              [
                info == null ? 'Distance $naText' : settings.formatDistance(info.distance),
                bearing == null ? 'Bearing $naText' : '${bearing.round() % 360}°',
                if (turn != null) turn,
              ].join(' · '),
              style: TextStyle(color: AppTheme.textPrimary, fontSize: 13.5),
            ),
          ]),
        ),
        IconButton(tooltip: 'Clear target', onPressed: onClear, icon: const Icon(Icons.close_rounded)),
      ]),
    );
  }
}

/// Pilihan sumber tujuan. "Pick a record on the map" hanya bila ada peta ([canPickRecord]).
Future<String?> showTargetSourceSheet(BuildContext context, {required bool canPickRecord}) =>
    showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SheetHandle(),
          ListTile(
            leading: const Icon(Icons.edit_location_alt_outlined),
            title: const Text('Enter coordinates'),
            onTap: () => Navigator.pop(context, 'coordinates'),
          ),
          if (canPickRecord)
            ListTile(
              leading: const Icon(Icons.touch_app_outlined),
              title: const Text('Pick a record on the map'),
              onTap: () => Navigator.pop(context, 'record'),
            ),
        ]),
      ),
    );

/// Dialog koordinat tujuan: desimal, derajat-menit, atau derajat-menit-detik.
Future<CompassTarget?> showTargetCoordinateDialog(BuildContext context) =>
    showDialog<CompassTarget>(context: context, builder: (_) => const _CoordinateDialog());

class _CoordinateDialog extends StatefulWidget {
  const _CoordinateDialog();

  @override
  State<_CoordinateDialog> createState() => _CoordinateDialogState();
}

class _CoordinateDialogState extends State<_CoordinateDialog> {
  final _lat = TextEditingController(), _lon = TextEditingController();
  String? _latError, _lonError;

  @override
  void dispose() {
    _lat.dispose();
    _lon.dispose();
    super.dispose();
  }

  void _submit() {
    final lat = parseAngle(_lat.text, negative: 'S', positive: 'N');
    final lon = parseAngle(_lon.text, negative: 'W', positive: 'E');
    setState(() {
      _latError = lat == null || lat.abs() > 90 ? 'Enter a latitude, e.g. -6.3 or S 6° 18.1′' : null;
      _lonError = lon == null || lon.abs() > 180 ? 'Enter a longitude, e.g. 106.7 or E 106° 43.9′' : null;
    });
    if (_latError != null || _lonError != null) return;
    Navigator.pop(
        context,
        CompassTarget(
            label: '${lat!.toStringAsFixed(6)}, ${lon!.toStringAsFixed(6)}', points: [LatLng(lat, lon)]));
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
        title: const Text('Target coordinates'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: _lat,
            autofocus: true,
            decoration: InputDecoration(labelText: 'Latitude', errorText: _latError, errorMaxLines: 2),
          ),
          TextField(
            controller: _lon,
            decoration: InputDecoration(labelText: 'Longitude', errorText: _lonError, errorMaxLines: 2),
            onSubmitted: (_) => _submit(),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Set target')),
        ],
      );
}
