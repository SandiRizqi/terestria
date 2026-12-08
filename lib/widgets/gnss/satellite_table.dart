import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../theme/app_theme.dart';
import 'gnss_style.dart';

/// Ringkasan tracked/used per konstelasi.
class ConstellationSummaryCard extends StatelessWidget {
  final GnssSnapshot snapshot;
  const ConstellationSummaryCard({super.key, required this.snapshot});

  @override
  Widget build(BuildContext context) {
    final sum = snapshot.byConstellation();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final e in sum.entries)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: colorOfSystem(e.key).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '${constellationLabel[e.key] ?? e.key}  ${e.value.used}/${e.value.tracked}'
              '${e.value.meanCn0 == null ? '' : ' · ${e.value.meanCn0!.toStringAsFixed(0)} dB-Hz'}',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: colorOfSystem(e.key)),
            ),
          ),
      ],
    );
  }
}

/// Tabel satelit: sistem/PRN, elevasi, azimut, C/N0 per band, used, eph,
/// lock, carrier phase. Digulir horizontal di layar sempit.
class SatelliteTable extends StatelessWidget {
  final List<GnssSatellite> satellites;
  const SatelliteTable({super.key, required this.satellites});

  @override
  Widget build(BuildContext context) {
    final sorted = [...satellites]..sort((a, b) {
        final ra = constellationOrder.indexOf(a.sys);
        final rb = constellationOrder.indexOf(b.sys);
        return ra != rb ? ra.compareTo(rb) : a.prn.compareTo(b.prn);
      });
    const head = TextStyle(fontSize: 11, fontWeight: FontWeight.w700);
    const cell = TextStyle(fontSize: 11);

    String carrier(GnssSatellite s) {
      if (s.signals.isEmpty) return '–';
      if (s.signals.any((g) => g.cycleSlip)) return 'slip';
      return s.signals.any((g) => g.adrValid) ? 'ok' : '–';
    }

    String lock(GnssSatellite s) {
      final l = s.signals.fold<double>(0, (m, g) => g.lockSec > m ? g.lockSec : m);
      return l <= 0 ? '–' : '${l.toStringAsFixed(0)}s';
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        headingRowHeight: 32,
        dataRowMinHeight: 28,
        dataRowMaxHeight: 40,
        columnSpacing: 14,
        horizontalMargin: 8,
        columns: const [
          DataColumn(label: Text('Sat', style: head)),
          DataColumn(label: Text('El', style: head), numeric: true),
          DataColumn(label: Text('Az', style: head), numeric: true),
          DataColumn(label: Text('C/N0 (band)', style: head)),
          DataColumn(label: Text('Used', style: head)),
          DataColumn(label: Text('Eph', style: head)),
          DataColumn(label: Text('Lock', style: head)),
          DataColumn(label: Text('Phase', style: head)),
        ],
        rows: [
          for (final s in sorted)
            DataRow(cells: [
              DataCell(Text(satelliteLabel(s),
                  style: cell.copyWith(
                      color: colorOfSystem(s.sys), fontWeight: FontWeight.w700))),
              DataCell(Text(s.el.toStringAsFixed(0), style: cell)),
              DataCell(Text(s.az.toStringAsFixed(0), style: cell)),
              DataCell(Text(
                  s.signals.isEmpty
                      ? '–'
                      : s.signals
                          .map((g) => '${g.cn0.toStringAsFixed(0)} ${g.band}')
                          .join('  '),
                  style: cell)),
              DataCell(Icon(s.used ? Icons.check : Icons.remove,
                  size: 16,
                  color: s.used ? AppTheme.successColor : AppTheme.textSecondary)),
              DataCell(Icon(s.hasEph ? Icons.check : Icons.remove,
                  size: 16,
                  color: s.hasEph ? AppTheme.successColor : AppTheme.textSecondary)),
              DataCell(Text(lock(s), style: cell)),
              DataCell(Text(carrier(s),
                  style: cell.copyWith(
                      color: carrier(s) == 'slip' ? AppTheme.errorColor : null))),
            ]),
        ],
      ),
    );
  }
}
