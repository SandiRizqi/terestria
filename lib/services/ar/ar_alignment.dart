import 'dart:math' as math;

import '../../utils/angles.dart';
import '../../widgets/map/compass_button.dart' show shortestDelta;
import 'ar_mesh.dart';

/// Memutar [p] searah jarum jam sebesar [degrees].
GroundPoint rotateClockwise(GroundPoint p, double degrees) {
  final r = degrees * math.pi / 180, c = math.cos(r), s = math.sin(r);
  return GroundPoint(p.east * c + p.north * s, -p.east * s + p.north * c);
}

double groundDistance(GroundPoint a, GroundPoint b) =>
    math.sqrt((a.east - b.east) * (a.east - b.east) + (a.north - b.north) * (a.north - b.north));

/// Mencocokkan ruang AR dengan dunia nyata (tasks/spec-ar-view.md (LociMap) §5). Titik AR ditulis sebagai
/// [GroundPoint] dengan east = x dan north = -z, jadi hanya perlu diputar sebesar [offset] dan digeser.
class ArAlignment {
  static const _maxSamples = 60;

  double? _compassEast, _compassNorth;
  int _compassCount = 0;
  double _compassSigma = 15;

  final _track = <({GroundPoint ar, GroundPoint gps, double accuracy})>[];
  double? _trackOffset;
  double _trackSigma = double.infinity;

  /// Arah yang ditetapkan user lewat "Adjust position"; mengalahkan kompas dan lintasan.
  double? manualOffset;

  GroundPoint? _anchorAr, _anchor;
  double _variance = 0;
  int _rejected = 0;

  /// Azimuth sejati dikurangi azimuth AR (derajat); null sampai arah diketahui.
  double? get offset => manualOffset ?? _measured;

  double? get _measured {
    final e = _compassEast;
    final compass = e == null ? null : math.atan2(e, _compassNorth!) * 180 / math.pi;
    final track = _trackOffset;
    if (track == null) return compass;
    if (compass == null) return _trackSigma <= 20 ? track : null;
    final wc = 1 / (_compassSigma * _compassSigma), wt = 1 / (_trackSigma * _trackSigma);
    return compass + shortestDelta(compass, track) * wt / (wc + wt);
  }

  /// True bila arah lebih ditentukan oleh lintasan jalan kaki daripada kompas.
  bool get correctedByWalking => _trackOffset != null && _trackSigma < _compassSigma;

  bool get ready => offset != null && _anchor != null;

  /// Sampel kompas yang diambil bersamaan dengan [cameraAzimuth] ruang AR.
  void addCompass({required double trueHeading, required double cameraAzimuth, double? accuracy}) {
    final r = shortestDelta(cameraAzimuth, trueHeading) * math.pi / 180;
    _compassCount++;
    // Rata-rata biasa dulu, lalu berat ke 50 sampel terakhir.
    final a = math.max(1 / _compassCount, 0.02);
    _compassEast = (_compassEast ?? 0) * (1 - a) + math.sin(r) * a;
    _compassNorth = (_compassNorth ?? 0) * (1 - a) + math.cos(r) * a;
    _compassSigma = (accuracy ?? 15).clamp(10, 60).toDouble();
  }

  /// Posisi GPS [gps] saat kamera ada di titik AR [ar].
  void addFix({required GroundPoint ar, required GroundPoint gps, required double accuracy}) {
    final acc = accuracy.clamp(0.02, 100).toDouble();
    if (_track.isEmpty || groundDistance(_track.last.ar, ar) >= 1) {
      _track.add((ar: ar, gps: gps, accuracy: acc));
      if (_track.length > _maxSamples) _track.removeAt(0);
      _fitTrack();
    }

    final predicted = positionAt(ar);
    if (predicted == null) {
      _anchorAr = ar;
      _anchor = gps;
      _variance = acc * acc;
      return;
    }
    _variance += 0.25; // pose AR bergeser perlahan
    final expected = math.sqrt(_variance + acc * acc);
    var gain = _variance / (_variance + acc * acc);
    if (groundDistance(predicted, gps) > 3 * expected) {
      // Lompatan: hampir diabaikan, kecuali GPS bertahan di sana 5 kali berturut-turut.
      if (++_rejected < 5) {
        gain *= 0.05;
      } else {
        gain = 1;
        _rejected = 0;
        _track.clear();
        _trackOffset = null;
        _trackSigma = double.infinity;
      }
    } else {
      _rejected = 0;
    }
    _anchorAr = ar;
    _anchor = GroundPoint(
      predicted.east + (gps.east - predicted.east) * gain,
      predicted.north + (gps.north - predicted.north) * gain,
    );
    _variance = gain == 1 ? acc * acc : _variance * (1 - gain);
  }

  /// Posisi di dunia nyata untuk titik AR [ar]; null sebelum fix pertama.
  GroundPoint? positionAt(GroundPoint ar) {
    final a = _anchor, from = _anchorAr;
    if (a == null || from == null) return null;
    final moved = rotateClockwise(GroundPoint(ar.east - from.east, ar.north - from.north), offset ?? 0);
    return GroundPoint(a.east + moved.east, a.north + moved.north);
  }

  /// Ruang AR dimulai ulang (pelacakan sempat hilang): semua yang terkait dengannya tidak berlaku lagi.
  void reset() {
    manualOffset = null;
    _compassEast = _compassNorth = null;
    _compassCount = 0;
    forgetPosition();
  }

  /// Posisi dan lintasan dibuang, arah kompas dan pilihan user tetap: fix berikutnya jadi patokan baru.
  void forgetPosition() {
    _track.clear();
    _trackOffset = null;
    _trackSigma = double.infinity;
    _anchorAr = _anchor = null;
    _variance = 0;
    _rejected = 0;
  }

  /// Putaran terbaik dari lintasan AR ke lintasan GPS. Dipakai setelah 10 m, bila panjang keduanya cocok.
  void _fitTrack() {
    _trackOffset = null;
    _trackSigma = double.infinity;
    if (_track.length < 6) return;
    var w = 0.0, ae = 0.0, an = 0.0, ge = 0.0, gn = 0.0;
    for (final s in _track) {
      final k = 1 / (s.accuracy * s.accuracy);
      w += k;
      ae += s.ar.east * k;
      an += s.ar.north * k;
      ge += s.gps.east * k;
      gn += s.gps.north * k;
    }
    ae /= w;
    an /= w;
    ge /= w;
    gn /= w;
    var dot = 0.0, cross = 0.0, arSize = 0.0, gpsSize = 0.0, reach = 0.0;
    for (final s in _track) {
      final k = 1 / (s.accuracy * s.accuracy) / w;
      final a = GroundPoint(s.ar.east - ae, s.ar.north - an), g = GroundPoint(s.gps.east - ge, s.gps.north - gn);
      dot += k * (a.east * g.east + a.north * g.north);
      cross += k * (a.north * g.east - a.east * g.north);
      arSize += k * (a.east * a.east + a.north * a.north);
      gpsSize += k * (g.east * g.east + g.north * g.north);
      reach = math.max(reach, groundDistance(s.ar, _track.first.ar));
    }
    if (reach < 10) return;
    final scale = math.sqrt(gpsSize / arSize);
    if (scale < 0.6 || scale > 1.6) return;
    // Galat GPS antar titik yang berdekatan jauh lebih kecil daripada akurasi mutlaknya.
    final relative = math.max(0.3, 0.3 / math.sqrt(w / _track.length));
    _trackOffset = math.atan2(cross, dot) * 180 / math.pi;
    _trackSigma = math.max(2, math.atan(relative / math.sqrt(arSize)) * 180 / math.pi);
  }
}

/// Arah dari [a] ke [b], derajat dari utara.
double groundAzimuth(GroundPoint a, GroundPoint b) =>
    normalize360(math.atan2(b.east - a.east, b.north - a.north) * 180 / math.pi);
