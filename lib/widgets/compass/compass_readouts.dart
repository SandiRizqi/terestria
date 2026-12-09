// Token AppTheme akan menjadi getter yang ikut mode gelap (tasks/todo-locimap-port.md D2), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/settings/app_settings.dart';
import '../../services/compass/compass_state.dart';
import '../../services/compass/position_readout.dart';
import '../../theme/app_theme.dart';

/// Teks untuk nilai yang tidak tersedia (spec kompas, tasks/spec-locimap-port.md P1 §4).
const naText = 'NA';

bool usesImperial(LengthUnit unit) => unit == LengthUnit.feet || unit == LengthUnit.miles;

/// Kecepatan: km/h, atau mph untuk satuan imperial (keputusan user 19 Nov 2026).
({String value, String unit}) speedText(double? mps, LengthUnit unit) {
  final imperial = usesImperial(unit);
  final u = imperial ? 'mph' : 'km/h';
  if (mps == null) return (value: naText, unit: u);
  final v = imperial ? mps * 2.236936 : mps * 3.6;
  return (value: v.toStringAsFixed(1), unit: u);
}

/// Panjang pendek (ketinggian, akurasi): m, atau ft untuk imperial.
({String value, String unit}) lengthText(double? meters, LengthUnit unit, {int decimals = 1}) {
  final imperial = usesImperial(unit);
  final u = imperial ? 'ft' : 'm';
  if (meters == null) return (value: naText, unit: u);
  final v = imperial ? meters / 0.3048 : meters;
  return (value: v.toStringAsFixed(decimals), unit: u);
}

/// Kotak angka di bawah dial (K3).
class CompassReadouts extends StatefulWidget {
  const CompassReadouts({super.key, required this.state, required this.lengthUnit, this.clock = DateTime.now});

  final CompassState state;
  final LengthUnit lengthUnit;
  final DateTime Function() clock;

  @override
  State<CompassReadouts> createState() => _CompassReadoutsState();
}

class _CompassReadoutsState extends State<CompassReadouts> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Jam berjalan per detik selama kompas tampil.
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final p = s.position;
    final unit = widget.lengthUnit;
    final speed = speedText(p?.speedMps, unit);
    final alt = lengthText(s.altitude ?? p?.altitude, unit, decimals: 0);
    final hor = lengthText(p?.horizontalAccuracy, unit);
    final ver = lengthText(p?.verticalAccuracy, unit);
    final tiles = <Widget>[
      ReadoutTile(icon: Icons.speed_rounded, label: 'Speed', value: speed.value, unit: speed.unit),
      ReadoutTile(
          icon: s.altitudeFromBarometer ? Icons.compress_rounded : Icons.terrain_rounded,
          label: 'Altitude',
          value: alt.value,
          unit: alt.unit),
      ReadoutTile(icon: Icons.gps_fixed_rounded, label: 'Hor. accuracy', value: hor.value, unit: hor.unit),
      ReadoutTile(icon: Icons.height_rounded, label: 'Ver. accuracy', value: ver.value, unit: ver.unit),
      ReadoutTile(
          icon: Icons.schedule_rounded, label: 'Time', value: DateFormat('HH:mm:ss').format(widget.clock())),
      ReadoutTile(icon: Icons.apartment_rounded, label: 'Floor', value: p?.floor?.toString() ?? naText),
      ReadoutTile(
          icon: Icons.compress_rounded,
          label: 'Pressure',
          value: s.pressureHpa?.toStringAsFixed(1) ?? naText,
          unit: 'hPa'),
      ReadoutTile(
          icon: Icons.explore_outlined,
          label: 'Declination',
          value: s.declination == null ? naText : declinationText(s.declination!)),
    ];
    return Container(
      decoration: BoxDecoration(color: AppTheme.cardBackground, borderRadius: BorderRadius.circular(16)),
      child: Column(children: [
        for (var i = 0; i < tiles.length; i += 2)
          IntrinsicHeight(
            child: Row(children: [
              Expanded(child: tiles[i]),
              VerticalDivider(width: 1, color: AppTheme.borderColor),
              Expanded(child: tiles[i + 1]),
            ]),
          ),
      ]),
    );
  }
}

/// Deklinasi: "0.8° E" / "1.2° W".
String declinationText(double deg) => '${deg.abs().toStringAsFixed(1)}° ${deg >= 0 ? 'E' : 'W'}';

class ReadoutTile extends StatelessWidget {
  const ReadoutTile({super.key, required this.icon, required this.label, required this.value, this.unit});

  final IconData icon;
  final String label;
  final String value;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final na = value == naText;
    return Semantics(
      label: '$label ${na ? 'not available' : '$value ${unit ?? ''}'}'.trim(),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(children: [
          Icon(icon, size: 22, color: AppTheme.textSecondary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(label, style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
              Text.rich(
                TextSpan(children: [
                  TextSpan(
                      text: value,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: na ? AppTheme.textSecondary : AppTheme.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()])),
                  if (unit != null && !na)
                    TextSpan(text: ' $unit', style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Baris koordinat di atas dial. [format] berganti saat diketuk (T3).
class CoordinateHeader extends StatelessWidget {
  const CoordinateHeader({super.key, required this.lines, required this.source, this.note, this.onTap});

  /// Dua baris (lintang, bujur) atau satu baris (UTM); kosong = NA.
  final List<({String label, String value})> lines;
  final FixSource? source;
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final items = lines.isEmpty
        ? [(label: 'Latitude', value: naText), (label: 'Longitude', value: naText)]
        : lines;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(children: [
          Row(children: [
            for (final l in items)
              Expanded(
                child: Column(children: [
                  Text(l.label, style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(l.value,
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            color: l.value == naText ? AppTheme.textSecondary : AppTheme.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()])),
                  ),
                ]),
              ),
          ]),
          const SizedBox(height: 4),
          Text(
            [
              if (source != null) source == FixSource.emlid ? 'Emlid' : 'Phone GPS',
              if (note != null) note!,
              if (onTap != null) 'Tap to change format',
            ].join(' · '),
            style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
          ),
        ]),
      ),
    );
  }
}
