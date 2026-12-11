import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'raw_gnss_service.dart';

/// Satu sesi rekam raw GNSS: `<id>.obs` (RINEX, ditulis native) + `<id>.json`
/// (sidecar, ditulis di sini). Sesi tanpa sidecar (app mati saat merekam)
/// tetap tampil dari info file.
class RawGnssSession {
  final String id;
  final DateTime startedAt;
  final DateTime? endedAt;
  final int? epochs;
  final List<String> systems;
  final String? deviceModel;
  final String obsPath;
  final int sizeBytes;

  /// Koreksi RTCM3 yang direkam bersama sesi; null = tidak ada.
  final String? basePath;

  const RawGnssSession({
    required this.id,
    required this.startedAt,
    required this.obsPath,
    required this.sizeBytes,
    this.endedAt,
    this.epochs,
    this.systems = const [],
    this.deviceModel,
    this.basePath,
  });

  /// Berkas sesi di HP: data mentah dan koreksinya.
  List<String> get paths => [obsPath, if (basePath != null) basePath!];

  static String? _baseOf(File obs) {
    final f = File(obs.path.replaceAll(RegExp(r'\.obs$'), '.rtcm3'));
    return f.existsSync() ? f.path : null;
  }

  static int _sizeOf(File obs) => [obs.path, _baseOf(obs)]
      .whereType<String>()
      .map(File.new)
      .where((f) => f.existsSync())
      .fold(0, (a, f) => a + f.lengthSync());

  Duration? get duration => endedAt?.difference(startedAt);

  Map<String, dynamic> toJson() => {
        'id': id,
        'startedAt': startedAt.toIso8601String(),
        'endedAt': endedAt?.toIso8601String(),
        'epochs': epochs,
        'systems': systems,
        'deviceModel': deviceModel,
      };

  static RawGnssSession? fromJson(Map<String, dynamic> j, File obs) {
    final started = DateTime.tryParse('${j['startedAt']}');
    if (started == null) return null;
    final sys = j['systems'];
    return RawGnssSession(
      id: '${j['id']}',
      startedAt: started,
      endedAt: DateTime.tryParse('${j['endedAt']}'),
      epochs: j['epochs'] is num ? (j['epochs'] as num).toInt() : null,
      systems: sys is List ? sys.map((e) => '$e').toList() : const [],
      deviceModel: j['deviceModel'] as String?,
      obsPath: obs.path,
      sizeBytes: _sizeOf(obs),
      basePath: _baseOf(obs),
    );
  }
}

class RawGnssRecordingStatus {
  final bool recording;
  final String? sessionId;
  final int epochs;
  final DateTime? startedAt;
  final String? error;

  const RawGnssRecordingStatus({
    required this.recording,
    this.sessionId,
    this.epochs = 0,
    this.startedAt,
    this.error,
  });

  static const idle = RawGnssRecordingStatus(recording: false);

  factory RawGnssRecordingStatus.fromMap(Map<dynamic, dynamic>? m) {
    if (m == null) return idle;
    final started = m['startedAt'];
    return RawGnssRecordingStatus(
      recording: m['recording'] == true,
      sessionId: m['sessionId'] as String?,
      epochs: m['epochs'] is num ? (m['epochs'] as num).toInt() : 0,
      startedAt: started is num
          ? DateTime.fromMillisecondsSinceEpoch(started.toInt())
          : null,
      error: m['error'] as String?,
    );
  }
}

/// Mengelola sesi rekam di `<documents>/rawgnss`.
class RawGnssRecordings {
  final Future<Directory> Function() _documentsDir;
  final RawGnssService _service;
  final DateTime Function() _now;

  RawGnssRecordings({
    Future<Directory> Function()? documentsDir,
    RawGnssService? service,
    DateTime Function()? now,
  })  : _documentsDir = documentsDir ?? getApplicationDocumentsDirectory,
        _service = service ?? RawGnssService.instance,
        _now = now ?? DateTime.now;

  /// Hasil olah ulang (RawGnssReprocessor) di samping rekamannya.
  static const positionsSuffix = '_positions.csv';
  static const pointsSuffix = '_points.csv';

  static final RawGnssRecordings instance = RawGnssRecordings();

  Future<Directory> sessionsDir() async =>
      Directory('${(await _documentsDir()).path}/rawgnss');

  /// `S20261208_104501` — aman untuk nama file & MARKER NAME RINEX.
  static String sessionIdFor(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'S${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }

  /// Kebalikan [sessionIdFor]; null bila bukan id sesi.
  static DateTime? startOf(String id) {
    final m = RegExp(r'^S(\d{8})_(\d{6})$').firstMatch(id);
    return m == null ? null : DateTime.tryParse('${m[1]}T${m[2]}');
  }

  Future<RawGnssRecordingStatus> status() async =>
      RawGnssRecordingStatus.fromMap(
          await _service.invokeMap('recordingStatus'));

  Future<RawGnssRecordingStatus> start() async {
    final dir = await sessionsDir();
    await dir.create(recursive: true);
    return RawGnssRecordingStatus.fromMap(await _service.invokeMap(
        'startRecording', {'dir': dir.path, 'sessionId': sessionIdFor(_now())}));
  }

  /// Selesaikan rekaman dan tulis sidecar. null bila tidak sedang merekam.
  Future<RawGnssSession?> stop() async {
    final before = await status();
    final r = await _service.invokeMap('stopRecording');
    if (r == null) return null;
    final obs = File('${r['obsPath']}');
    final id = '${r['sessionId']}';
    final session = RawGnssSession(
      id: id,
      startedAt: before.startedAt ?? _now(),
      endedAt: _now(),
      epochs: r['epochs'] is num ? (r['epochs'] as num).toInt() : null,
      systems: r['systems'] is List
          ? (r['systems'] as List).map((e) => '$e').toList()
          : const [],
      deviceModel: r['deviceModel'] as String?,
      obsPath: obs.path,
      sizeBytes: RawGnssSession._sizeOf(obs),
      basePath: RawGnssSession._baseOf(obs),
    );
    await File('${obs.parent.path}/$id.json')
        .writeAsString(jsonEncode(session.toJson()));
    return session;
  }

  /// Semua sesi selesai, terbaru dulu. Sisa rekaman yatim diselesaikan dulu.
  Future<List<RawGnssSession>> list() async {
    final dir = await sessionsDir();
    if (!await dir.exists()) return const [];
    try {
      await _service.invokeMap('finalizeOrphans', {'dir': dir.path});
    } on RawGnssException {
      // Tetap tampilkan yang sudah ada.
    }
    final out = <RawGnssSession>[];
    await for (final f in dir.list()) {
      if (f is! File || !f.path.endsWith('.obs')) continue;
      final id = f.uri.pathSegments.last.replaceAll('.obs', '');
      final side = File('${dir.path}/$id.json');
      RawGnssSession? s;
      if (await side.exists()) {
        try {
          s = RawGnssSession.fromJson(
              jsonDecode(await side.readAsString()) as Map<String, dynamic>, f);
        } catch (_) {
          s = null;
        }
      }
      s ??= RawGnssSession(
        id: id,
        // App mati saat merekam: waktu mulai ada di nama, waktu berkas = akhir.
        startedAt: startOf(id) ?? (await f.stat()).modified,
        endedAt: startOf(id) == null ? null : (await f.stat()).modified,
        obsPath: f.path,
        sizeBytes: RawGnssSession._sizeOf(f),
        basePath: RawGnssSession._baseOf(f),
      );
      out.add(s);
    }
    out.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return out;
  }

  Future<void> delete(String id) async {
    final dir = await sessionsDir();
    for (final ext in [
      '.obs',
      '.rtcm3',
      '.json',
      '.obs.part',
      positionsSuffix,
      pointsSuffix,
    ]) {
      final f = File('${dir.path}/$id$ext');
      if (await f.exists()) await f.delete();
    }
  }

  /// Hapus sesi yang dimulai lebih lama dari [age]. Return jumlah terhapus.
  Future<int> deleteOlderThan(Duration age) async {
    final cutoff = _now().subtract(age);
    var n = 0;
    for (final s in await list()) {
      if (s.startedAt.isBefore(cutoff)) {
        await delete(s.id);
        n++;
      }
    }
    return n;
  }
}
