import 'dart:io';
import 'dart:math' as math;

import '../../models/geo_data_model.dart';
import '../database_service.dart';
import 'daily_orbits.dart';
import 'phone_rtk_controller.dart';
import 'raw_gnss_recordings.dart';
import 'raw_gnss_service.dart';

/// Satu titik record dengan posisi hasil olah ulang di sampingnya.
class ReprocessedPoint {
  final GeoData record;
  final int index;
  final GeoPoint before;
  final GeoPoint after;
  const ReprocessedPoint(this.record, this.index, this.before, this.after);

  /// Pergeseran horizontal (m).
  double get shift {
    const mPerDeg = 111320.0;
    final dn = (after.latitude - before.latitude) * mPerDeg;
    final de = (after.longitude - before.longitude) *
        mPerDeg *
        math.cos(before.latitude * math.pi / 180);
    return math.sqrt(dn * dn + de * de);
  }
}

class ReprocessResult {
  final int epochs;
  final int fix;
  final int float;
  final int dgps;
  final List<ReprocessedPoint> points;

  /// CSV posisi per epoch, lalu CSV titik bila ada.
  final List<String> files;

  const ReprocessResult({
    required this.epochs,
    required this.fix,
    required this.float,
    required this.dgps,
    required this.points,
    required this.files,
  });

  int get positions => fix + float + dgps;
}

/// Mengolah ulang rekaman Phone RTK di HP. Hasilnya berkas terpisah;
/// koordinat record tidak pernah diubah (SPEC §8).
class RawGnssReprocessor {
  RawGnssReprocessor({
    RawGnssService? service,
    DailyOrbits? orbits,
    Future<List<GeoData>> Function(DateTime from, DateTime to)? loadRecords,
    Future<T> Function<T>(Future<T> Function() action)? whileStopped,
  })  : _service = service ?? RawGnssService.instance,
        _orbits = orbits ?? DailyOrbits(),
        _loadRecords = loadRecords ?? DatabaseService().loadGeoDataBetween,
        _whileStopped = whileStopped ?? PhoneRtkController.instance.whilePaused;

  final RawGnssService _service;
  final DailyOrbits _orbits;
  final Future<List<GeoData>> Function(DateTime, DateTime) _loadRecords;
  final Future<T> Function<T>(Future<T> Function()) _whileStopped;

  /// 0..1 selama [run] berjalan.
  Future<double> progress() => _service.reprocessProgress();
  Future<void> cancel() => _service.cancelReprocess();

  /// Base dari [basePath] (RTCM3 atau RINEX observasi, boleh .gz), atau dari
  /// koreksi yang direkam bersama sesi. [averageSeconds] = lama rata-rata titik.
  Future<ReprocessResult> run(
    RawGnssSession session, {
    String? basePath,
    int averageSeconds = 30,
  }) async {
    final base = basePath ?? session.basePath;
    if (base == null) {
      throw const RawGnssException(
          'NO_BASE', 'This recording has no corrections. Choose a base file.');
    }
    final stem = session.obsPath.replaceAll(RegExp(r'\.obs$'), '');
    final out = '$stem${RawGnssRecordings.positionsSuffix}';
    final opened = await _gunzipped(base);
    final Map<dynamic, dynamic> counts;
    try {
      final orbits = await _orbitFiles(session.startedAt);
      counts = await _whileStopped(() => _service.reprocess(
          obs: session.obsPath, base: opened, out: out, orbits: orbits));
    } finally {
      if (opened != base) await File(opened).parent.delete(recursive: true);
    }
    int n(String k) => (counts[k] as num?)?.toInt() ?? 0;

    final epochs = parsePositions(await File(out).readAsLines());
    final points = await _matchPoints(epochs, averageSeconds);
    final pointsFile = File('$stem${RawGnssRecordings.pointsSuffix}');
    if (points.isEmpty) {
      if (await pointsFile.exists()) await pointsFile.delete();
    } else {
      await pointsFile.writeAsString(pointsCsv(points));
    }
    return ReprocessResult(
      epochs: n('epochs'),
      fix: n('fix'),
      float: n('float'),
      dgps: n('dgps'),
      points: points,
      files: [out, if (points.isNotEmpty) pointsFile.path],
    );
  }

  Future<List<String>> _orbitFiles(DateTime at) async {
    try {
      return await _orbits.files(at: at);
    } catch (_) {
      return const []; // rekaman koreksi biasanya sudah membawa orbit
    }
  }

  Future<String> _gunzipped(String path) async {
    if (!path.toLowerCase().endsWith('.gz')) return path;
    final dir = await Directory.systemTemp.createTemp('rtkbase');
    final out = File('${dir.path}/base.dat');
    try {
      await File(path).openRead().transform(gzip.decoder).pipe(out.openWrite());
    } on Exception {
      await dir.delete(recursive: true);
      throw const RawGnssException(
          'BAD_BASE', 'The base file could not be unpacked');
    }
    return out.path;
  }

  /// Baris CSV mesin → titik (waktu UTC, tinggi elipsoid).
  static List<GeoPoint> parsePositions(List<String> lines) => [
        for (final line in lines.skip(1))
          if (line.split(',') case final c when c.length >= 11)
            GeoPoint(
              timestamp: DateTime.parse(c[0]),
              latitude: double.parse(c[1]),
              longitude: double.parse(c[2]),
              altitude: double.parse(c[3]),
              fixQuality: c[4],
              accuracy: math.sqrt(math.pow(double.parse(c[5]), 2) +
                  math.pow(double.parse(c[6]), 2)),
              satelliteCount: int.parse(c[8]),
            ),
      ];

  /// Titik rata-rata Phone RTK yang diambil selama rekaman, dirata-rata lagi
  /// dari epoch hasil olah ulang pada detik-detik yang sama.
  Future<List<ReprocessedPoint>> _matchPoints(
      List<GeoPoint> epochs, int averageSeconds) async {
    if (epochs.isEmpty) return const [];
    final from = epochs.first.timestamp, to = epochs.last.timestamp;
    final out = <ReprocessedPoint>[];
    for (final record in await _loadRecords(from, to)) {
      for (final (i, p) in record.points.indexed) {
        final n = p.samples;
        if (n == null || p.fixQuality == null) continue; // null = rata-rata GPS HP biasa
        final end = p.timestamp.add(const Duration(seconds: 1));
        final start = p.timestamp
            .subtract(Duration(seconds: math.max(n, averageSeconds)));
        final after = averageRtkPoints([
          for (final e in epochs)
            if (!e.timestamp.isBefore(start) && !e.timestamp.isAfter(end)) e,
        ]);
        // Terlalu sedikit epoch = jeda sinyal, bukan pembanding yang adil.
        if (after == null || after.samples! < 5) continue;
        out.add(ReprocessedPoint(record, i, p, after));
      }
    }
    return out;
  }

  static String pointsCsv(List<ReprocessedPoint> points) {
    final b = StringBuffer('record_id,point,recorded_at_utc,'
        'latitude,longitude,quality,'
        'new_latitude,new_longitude,new_ellipsoid_height_m,new_quality,'
        'new_accuracy_m,new_samples,shift_m\n');
    for (final p in points) {
      b.writeln([
        p.record.id,
        p.index + 1,
        p.before.timestamp.toUtc().toIso8601String(),
        p.before.latitude,
        p.before.longitude,
        p.before.fixQuality ?? '',
        p.after.latitude,
        p.after.longitude,
        p.after.altitude?.toStringAsFixed(3) ?? '',
        p.after.fixQuality ?? '',
        p.after.accuracy?.toStringAsFixed(3) ?? '',
        p.after.samples,
        p.shift.toStringAsFixed(3),
      ].join(','));
    }
    return b.toString();
  }
}
