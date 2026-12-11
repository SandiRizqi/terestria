import 'package:flutter/material.dart';

import '../../services/gps/phone_rtk_controller.dart' show correctionProblem;
import '../../services/gps/rtk_solution.dart';
import '../../services/layer_import/prj_projection.dart' show utmZone;
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';
import 'gnss_style.dart' show ResponsiveCards;

/// Selisih GPST − UTC (detik kabisat sejak 2017).
const int gpsUtcLeapSeconds = 18;

class UtmCoord {
  final int zone;
  final bool south;
  final double easting;
  final double northing;
  const UtmCoord(this.zone, this.south, this.easting, this.northing);
  String get label => '$zone${south ? 'S' : 'N'}';
}

UtmCoord utmFor(double lat, double lon) {
  final zone = ((lon + 180) / 6).floor().clamp(0, 59) + 1;
  final south = lat < 0;
  final en = utmZone(zone, south: south).forward(lon, lat);
  return UtmCoord(zone, south, en[0], en[1]);
}

Color rtkQualityColor(String label) => switch (label) {
      'fix' => const Color(0xFF2E7D32),
      'float' => const Color(0xFFEF6C00),
      'dgps' => const Color(0xFF1565C0),
      'autonomous' => const Color(0xFFC62828),
      _ => Colors.grey,
    };

/// Persentase epoch FIX sejak mesin mulai.
class FixRatio {
  int _fix = 0, _total = 0;
  void add(RtkSolution s) {
    if (!s.hasPosition) return;
    _total++;
    if (s.q == 1) _fix++;
  }

  int get total => _total;
  double? get percent => _total == 0 ? null : 100 * _fix / _total;
  void reset() => _fix = _total = 0;
}

String _f(double v, int d) => v.toStringAsFixed(d);

Widget _row(String label, String value, {Color? color}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label,
                style: TextStyle(
                    fontSize: 13, color: AppTheme.textSecondary)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: color ?? AppTheme.textPrimary)),
          ),
        ],
      ),
    );

Widget _card(String title, List<Widget> rows) => TemplateGroupCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          const SizedBox(height: 6),
          ...rows,
        ],
      ),
    );

/// Tab Solution: posisi, status fix, akurasi, DOP, waktu.
class RtkSolutionPanel extends StatelessWidget {
  final RtkSolution? solution;
  final double? fixPercent;
  const RtkSolutionPanel({super.key, this.solution, this.fixPercent});

  @override
  Widget build(BuildContext context) {
    final s = solution;
    if (s == null) {
      return _card('Solution', [
        Text(
            'No Phone RTK solution yet. Select Phone RTK in Location Provider '
            'and stand under open sky.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
      ]);
    }
    final label = s.qualityLabel;
    final color = rtkQualityColor(label);
    final utm = s.hasPosition ? utmFor(s.lat, s.lon) : null;
    final gpst = s.time.toUtc().add(const Duration(seconds: gpsUtcLeapSeconds));
    String t(DateTime d) => d.toIso8601String().substring(11, 19);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const Key('rtkStatus'),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
          decoration: BoxDecoration(
              color: color, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            const Icon(Icons.gps_fixed, color: Colors.white),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label == 'none' ? 'NO SOLUTION' : label.toUpperCase(),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800)),
            ),
            if (fixPercent != null)
              Text('${_f(fixPercent!, 0)} % FIX',
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(height: 12),
        ResponsiveCards(children: [
          _card('Position (WGS84)', [
            _row('Latitude', s.hasPosition ? _f(s.lat, 8) : '—'),
            _row('Longitude', s.hasPosition ? _f(s.lon, 8) : '—'),
            _row('Ellipsoid height', s.hasPosition ? '${_f(s.h, 3)} m' : '—'),
            if (utm != null) ...[
              _row('UTM zone', utm.label),
              _row('Easting', '${_f(utm.easting, 3)} m'),
              _row('Northing', '${_f(utm.northing, 3)} m'),
            ],
          ]),
          _card('Accuracy', [
            _row('Horizontal (σ)', '${_f(s.horizontalAccuracy, 3)} m',
                color: color),
            _row('σ N / E / U',
                '${_f(s.sdn, 3)} / ${_f(s.sde, 3)} / ${_f(s.sdu, 3)} m'),
            _row('Ratio (AR)', _f(s.ratio, 1)),
            _row('Satellites', '${s.ns}'),
            _row('Correction age', s.age > 0 ? '${_f(s.age, 1)} s' : '—'),
          ]),
          _card('DOP', [
            _row('GDOP / PDOP', '${_f(s.gdop, 1)} / ${_f(s.pdop, 1)}'),
            _row('HDOP / VDOP', '${_f(s.hdop, 1)} / ${_f(s.vdop, 1)}'),
          ]),
          _card('Time', [
            _row('UTC', t(s.time.toUtc())),
            _row('GPST', t(gpst)),
          ]),
        ]),
      ],
    );
  }
}

/// Tab Base: aliran koreksi NTRIP dan stasiun base.
class RtkCorrectionsPanel extends StatelessWidget {
  final RtkSolution? solution;
  final String? mountpoint;
  final bool noCorrections;
  const RtkCorrectionsPanel(
      {super.key, this.solution, this.mountpoint, this.noCorrections = false});

  @override
  Widget build(BuildContext context) {
    final s = solution;
    if (noCorrections) {
      return _card('Corrections', const [
        Text(
            'No NTRIP account set — Phone RTK runs without corrections '
            '(autonomous only). Enter your InaCORS account in Location Provider.',
            style: TextStyle(fontSize: 13, color: AppTheme.warningColor)),
      ]);
    }
    if (s == null) {
      return _card('Corrections', [
        Text(
            'Correction stream (NTRIP) and base details appear here when '
            'Phone RTK runs.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
      ]);
    }
    final st = s.ntrip.state;
    final ok = st == 'streaming';
    final msgs = [...s.rtcmMsgs]..sort((a, b) => a.type.compareTo(b.type));
    final problem =
        correctionProblem(s, mountpoint: s.base?.mountpoint ?? mountpoint);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TemplateGroupCard(
              padding: const EdgeInsets.all(12),
              child: Text(problem,
                  style: const TextStyle(
                      fontSize: 13, color: AppTheme.warningColor)),
            ),
          ),
        ResponsiveCards(children: [
          _card('NTRIP', [
            _row('State', st.toUpperCase(),
                color: ok ? const Color(0xFF2E7D32) : const Color(0xFFEF6C00)),
            _row('Mountpoint', s.base?.mountpoint ?? mountpoint ?? '—'),
            _row('Data rate', '${_f(s.rtcmBps, 0)} B/s'),
            _row('Received', '${(s.ntrip.bytes / 1024).toStringAsFixed(1)} kB'),
            if (s.ntrip.message.isNotEmpty) _row('Message', s.ntrip.message),
          ]),
          _card('Base station', [
            _row(
                'Position',
                s.base == null
                    ? 'Not received yet (RTCM 1005/1006)'
                    : '${_f(s.base!.lat, 7)}, ${_f(s.base!.lon, 7)}'),
            if (s.base != null) _row('Height', '${_f(s.base!.h, 3)} m'),
            _row('Baseline',
                s.baselineKm > 0 ? '${_f(s.baselineKm, 2)} km' : '—',
                color: s.baselineKm > 20 ? const Color(0xFFEF6C00) : null),
            _row('Base satellites', '${s.baseSats.length}'),
            _row('Common satellites', '${s.nbase}'),
          ]),
          if (ok && !s.hasRtcmEphemeris)
            const TemplateGroupCard(
              padding: EdgeInsets.all(12),
              child: Text(
                'This mountpoint sends no ephemeris (RTCM 1019/1020/1042/1046). '
                'Phone RTK cannot compute a position without it — choose another '
                'mountpoint.',
                style: TextStyle(fontSize: 13, color: AppTheme.errorColor),
              ),
            ),
          _card('RTCM messages', [
            if (msgs.isEmpty)
              Text('None received yet.',
                  style:
                      TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
            for (final m in msgs)
              _row('${m.type}', '${_f(m.age, 1)} s ago',
                  color: m.age > 30 ? const Color(0xFFEF6C00) : null),
          ]),
        ]),
      ],
    );
  }
}
