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

  const RawGnssSession({
    required this.id,
    required this.startedAt,
    required this.obsPath,
    required this.sizeBytes,
    this.endedAt,
    this.epochs,
    this.systems = const [],
    this.deviceModel,
  });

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
      sizeBytes: obs.existsSync() ? obs.lengthSync() : 0,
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

  static final RawGnssRecordings instance = RawGnssRecordings();

  Future<Directory> sessionsDir() async =>
      Directory('${(await _documentsDir()).path}/rawgnss');

  /// `S20261208_104501` — aman untuk nama file & MARKER NAME RINEX.
  static String sessionIdFor(DateTime t) {
    String two(int v) => v.toString().padLeft(2, '0');
    return 'S${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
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
      sizeBytes: obs.existsSync() ? obs.lengthSync() : 0,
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
        startedAt: (await f.stat()).modified,
        obsPath: f.path,
        sizeBytes: await f.length(),
      );
      out.add(s);
    }
    out.sort((a, b) => b.startedAt.compareTo(a.startedAt));
    return out;
  }

  Future<void> delete(String id) async {
    final dir = await sessionsDir();
    for (final ext in ['.obs', '.json', '.obs.part']) {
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
