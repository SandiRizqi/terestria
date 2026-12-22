import 'dart:math' as math;

import 'rtk_solution.dart';

/// Ringkasan sesi Phone RTK untuk log: mutu posisi, sinyal satelit yang putus,
/// dan apa yang dikirim caster. Tanpa ini penyebab "tidak pernah Fix" atau
/// "mountpoint diam" tidak bisa dibedakan dari log HP user.
class RtkSessionLog {
  /// Diagnosis dari RtkEngine.kt bila tidak ada data satelit mentah.
  static const noSignals = 'no GNSS signals from the phone';

  /// Jeda antar data satelit di atas ini memutus carrier phase.
  static const gapLimit = Duration(milliseconds: 2500);

  static const _first = Duration(minutes: 1);
  static const _every = Duration(minutes: 5);
  static const _repeatMessage = Duration(minutes: 1);

  DateTime? _since;
  DateTime? _lastSignal;
  Duration _period = _first;
  RtkSolution? _last;
  String? _mountpoint;
  int _startBytes = 0;
  final _quality = <String, int>{};
  int _gaps = 0;
  Duration _gapTotal = Duration.zero;
  Duration _gapLongest = Duration.zero;
  final _messages = <String, DateTime>{};
  String _lastMessage = '';

  /// Baris yang perlu dicatat setelah solusi [s].
  List<String> add(RtkSolution s, {String? mountpoint}) {
    final out = <String>[];
    if (_since == null) {
      _since = s.time;
      _startBytes = s.ntrip.bytes;
      _lastSignal = s.time;
    }
    // Mesin dimulai ulang (ganti mountpoint): hitungan byte dari nol lagi.
    if (s.ntrip.bytes < (_last?.ntrip.bytes ?? 0)) _startBytes = 0;
    _last = s;
    _mountpoint = mountpoint;

    if (s.diagnosis != noSignals) {
      _addGap(s.time);
      _quality.update(s.qualityLabel, (n) => n + 1, ifAbsent: () => 1);
    }

    final message = _clean(s.ntrip.message);
    if (message.isNotEmpty) {
      final at = _messages[message];
      if (at == null || s.time.difference(at) >= _repeatMessage) {
        // Pesan yang tidak berubah dicatat sekali saja.
        if (message != _lastMessage) out.add('NTRIP: $message');
        _messages[message] = s.time;
      }
    }
    _lastMessage = message;

    if (s.time.difference(_since!) >= _period) {
      _period = _every;
      out.add(_summary(s.time));
      _restart(s);
    }
    return out;
  }

  /// Sesi berakhir: ringkasan sisa, lalu mulai dari awal.
  List<String> finish() {
    final last = _last, since = _since;
    final out = last != null &&
            since != null &&
            last.time.difference(since) >= const Duration(seconds: 10)
        ? [_summary(last.time)]
        : const <String>[];
    _since = _lastSignal = _last = null;
    _period = _first;
    _messages.clear();
    _lastMessage = '';
    _clearCounts();
    return out;
  }

  void _addGap(DateTime now) {
    final gap = now.difference(_lastSignal!);
    _lastSignal = now;
    if (gap <= gapLimit) return;
    _gaps++;
    _gapTotal += gap;
    if (gap > _gapLongest) _gapLongest = gap;
  }

  void _restart(RtkSolution s) {
    _since = s.time;
    _startBytes = s.ntrip.bytes;
    _clearCounts();
  }

  void _clearCounts() {
    _quality.clear();
    _gaps = 0;
    _gapTotal = _gapLongest = Duration.zero;
  }

  String _summary(DateTime now) {
    // Jeda yang masih berlangsung.
    if (now.difference(_lastSignal!) > gapLimit) _addGap(now);
    final s = _last!;
    final minutes = now.difference(_since!).inSeconds / 60;
    final types = {for (final m in s.rtcmMsgs) m.type}.toList()..sort();
    int n(String q) => _quality[q] ?? 0;
    String sec(Duration d) => (d.inMilliseconds / 1000).toStringAsFixed(1);
    return 'Phone RTK last ${minutes.toStringAsFixed(1)} min: '
        'fix ${n('fix')}, float ${n('float')}, dgps ${n('dgps')}, '
        'none ${n('none')}'
        ' | signal gaps $_gaps, ${sec(_gapTotal)} s in total, longest '
        '${sec(_gapLongest)} s'
        ' | corrections ${math.max(0, s.ntrip.bytes - _startBytes)} bytes'
        '${_mountpoint == null ? '' : ' from $_mountpoint'}, RTCM '
        '${types.isEmpty ? 'none' : types.join(',')}, '
        '${s.baseSats.length} base satellites';
  }

  static String _clean(String m) {
    final line = m.replaceAll(RegExp(r'\s+'), ' ').trim();
    return line.length > 120 ? line.substring(0, 120) : line;
  }
}
