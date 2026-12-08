import 'package:flutter/material.dart';

import '../../services/gps/gnss_status_model.dart';
import '../../theme/app_theme.dart';
import 'gnss_style.dart';

/// Bar C/N0 per satelit per frekuensi (L1 & L5 berdampingan), horizontal agar
/// muat di layar 360 dp. Skala 0–50 dB-Hz.
class SnrBars extends StatelessWidget {
  final List<GnssSatellite> satellites;

  const SnrBars({super.key, required this.satellites});

  static const double maxCn0 = 50;

  @override
  Widget build(BuildContext context) {
    final sorted = [...satellites]..sort((a, b) {
        final ra = constellationOrder.indexOf(a.sys);
        final rb = constellationOrder.indexOf(b.sys);
        return ra != rb ? ra.compareTo(rb) : a.prn.compareTo(b.prn);
      });
    if (sorted.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('No satellites in view yet.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.textSecondary)),
      );
    }
    return Column(
      children: [
        const _Legend(),
        const SizedBox(height: 8),
        for (final s in sorted) _SatRow(s),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) {
    Widget item(Color c, String t) => Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, color: c),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(fontSize: 11)),
        ]);
    return Wrap(spacing: 12, runSpacing: 4, children: [
      item(AppTheme.errorColor, '< 25'),
      item(AppTheme.warningColor, '25–35'),
      item(AppTheme.successColor, '> 35 dB-Hz'),
    ]);
  }
}

class _SatRow extends StatelessWidget {
  final GnssSatellite s;
  const _SatRow(this.s);

  @override
  Widget build(BuildContext context) {
    final sigs = s.signals.isEmpty
        ? const [GnssSignal(band: '—', cn0: 0, adrValid: false, cycleSlip: false, lockSec: 0)]
        : s.signals;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(satelliteLabel(s),
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colorOfSystem(s.sys),
                    decoration: s.used ? null : TextDecoration.lineThrough)),
          ),
          Expanded(
            child: Column(
              children: [
                for (final g in sigs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Row(children: [
                      SizedBox(
                          width: 34,
                          child: Text(g.band,
                              style: const TextStyle(
                                  fontSize: 10, color: AppTheme.textSecondary))),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            minHeight: 10,
                            value: (g.cn0 / SnrBars.maxCn0).clamp(0, 1),
                            backgroundColor: Colors.grey.shade200,
                            color: colorOfCn0(g.cn0),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 34,
                        child: Text(g.cn0 > 0 ? g.cn0.toStringAsFixed(0) : '–',
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontSize: 11)),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
