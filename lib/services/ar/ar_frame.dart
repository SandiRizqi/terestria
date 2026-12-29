import 'dart:math' as math;
import 'dart:typed_data';

import '../../utils/angles.dart';

enum ArTracking { normal, limited, none }

enum ArTrackingIssue { initializing, motion, features, light, relocalizing, other }

/// Satu pembaruan dari sesi AR native (tasks/spec-ar-view.md (LociMap) §5). Ruang AR: meter, y ke atas,
/// arah mendatarnya bebas (bukan utara).
class ArFrame {
  const ArFrame._({
    required this.tracking,
    required this.issue,
    required this.view,
    required this.projection,
    required this.fps,
    required this.groundY,
    required this.restarted,
  });

  final ArTracking tracking;

  /// Alasan pelacakan tidak normal; null bila tidak diketahui atau normal.
  final ArTrackingIssue? issue;

  /// Matriks 4x4 per kolom, sesuai orientasi layar saat ini.
  final Float64List view, projection;

  final double fps;

  /// Tinggi tanah di ruang AR; null sampai bidang yang cocok terdeteksi.
  final double? groundY;

  /// Ruang AR berganti sejak pembaruan sebelumnya (iPhone: setelah interupsi, mis. telepon masuk), jadi
  /// arah dan letak yang sudah dihitung tidak berlaku lagi.
  final bool restarted;

  double get cameraX => -(view[0] * view[12] + view[1] * view[13] + view[2] * view[14]);
  double get cameraY => -(view[4] * view[12] + view[5] * view[13] + view[6] * view[14]);
  double get cameraZ => -(view[8] * view[12] + view[9] * view[13] + view[10] * view[14]);

  /// Arah hadap kamera, derajat searah jarum jam dari -Z ruang AR; null bila HP hampir menghadap lurus
  /// ke atas atau ke bawah.
  double? get cameraAzimuth {
    final x = -view[2], z = -view[10];
    if (x * x + z * z < 0.03) return null; // dalam ±10° dari tegak lurus
    return normalize360(math.atan2(x, -z) * 180 / math.pi);
  }

  /// Null bila pesan tidak lengkap; aliran berikutnya tetap dipakai.
  static ArFrame? fromMap(Map<Object?, Object?> m) {
    final view = m['view'], projection = m['projection'];
    if (view is! Float64List || view.length != 16) return null;
    if (projection is! Float64List || projection.length != 16) return null;
    final tracking = ArTracking.values.asNameMap()[m['tracking']] ?? ArTracking.none;
    final issue = m['issue'];
    final cameraY = -(view[4] * view[12] + view[5] * view[13] + view[6] * view[14]);
    return ArFrame._(
      tracking: tracking,
      issue: issue == null ? null : ArTrackingIssue.values.asNameMap()[issue] ?? ArTrackingIssue.other,
      view: view,
      projection: projection,
      fps: (m['fps'] as num?)?.toDouble() ?? 0,
      groundY: _pickGround(m['planes'], cameraY),
      restarted: m['restarted'] == true,
    );
  }

  /// [planes]: pasangan tinggi dan luas tiap bidang mendatar. Tanah = bidang terluas pada jarak wajar
  /// di bawah HP yang dipegang, supaya meja dan langit-langit tidak ikut.
  static double? _pickGround(Object? planes, double cameraY) {
    if (planes is! Float64List) return null;
    double? best;
    var bestArea = 0.0;
    for (var i = 0; i + 1 < planes.length; i += 2) {
      final below = cameraY - planes[i];
      if (below < 0.5 || below > 2.5 || planes[i + 1] <= bestArea) continue;
      best = planes[i];
      bestArea = planes[i + 1];
    }
    return best;
  }
}
