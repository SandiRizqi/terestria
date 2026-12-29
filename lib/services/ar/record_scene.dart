import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:latlong2/latlong.dart';

import '../../theme/app_theme.dart';
import 'ar_alignment.dart';
import 'ar_mesh.dart';
import 'local_frame.dart';
import 'ribbon.dart';
import 'route_scene.dart' show mergeByColor;

enum FieldShape { point, line, area }

/// Record project atau fitur layer yang bisa tampil di Camera view.
class FieldFeature {
  const FieldFeature({
    required this.id,
    required this.name,
    required this.shape,
    required this.parts,
    required this.color,
    this.source,
  });

  final String id, name;
  final FieldShape shape;

  /// Titik: satu koordinat per bagian. Garis: tiap jalur. Area: tiap cincin (tidak perlu ditutup).
  final List<List<LatLng>> parts;
  final Color color;

  /// Record yang dibuka saat labelnya diketuk; null untuk fitur layer, yang tidak punya detail.
  final Object? source;
}

/// Fitur di sekitar user, sudah dalam meter lokal dan dipotong sejauh jangkauan.
class NearbyFeature {
  const NearbyFeature(this.feature, this.distance, this.parts, this.anchors);

  final FieldFeature feature;

  /// Jarak ke bagian terdekat.
  final double distance;
  final List<List<GroundPoint>> parts;

  /// Tempat label boleh berdiri, dari yang terdekat. Garis dan area punya satu per arah, supaya
  /// labelnya terlihat ke mana pun kamera menghadap.
  final List<GroundPoint> anchors;
}

typedef Nearby = ({List<NearbyFeature> shown, int total});

/// Yang tampil di kamera sama dengan yang ada di peta kecil: jarak ini mencapai sudutnya.
const cameraRange = 125.0;

/// Kebun rapat bisa punya ratusan pohon dalam jarak itu.
const maxNearby = 300;

/// Label lebih dari ini menutupi gambar kamera; yang terdekat didahulukan.
const maxLabels = 12;

/// Paling banyak [limit] fitur terdekat dalam [range] meter dari [from]; [total] sebelum dibatasi.
Nearby nearbyFeatures(Iterable<FieldFeature> features, LocalFrame frame, GroundPoint from,
    {double range = cameraRange, int limit = maxNearby}) {
  final found = <NearbyFeature>[];
  for (final f in features) {
    final parts = <List<GroundPoint>>[];
    if (f.shape == FieldShape.point) {
      for (final part in f.parts) {
        for (final p in part) {
          final q = frame.toLocal(p);
          if (groundDistance(from, q) <= range) parts.add([q]);
        }
      }
    } else {
      for (final part in f.parts) {
        final line = [for (final p in part) frame.toLocal(p)];
        if (f.shape == FieldShape.area && line.length > 2) line.add(line.first);
        parts.addAll(clipToCircle(line, from, range));
      }
    }
    if (parts.isEmpty) continue;
    final (distance, anchors) = _anchors(parts, from, f.shape);
    found.add(NearbyFeature(f, distance, parts, anchors));
  }
  found.sort((a, b) => a.distance.compareTo(b.distance));
  return (shown: found.take(limit).toList(), total: found.length);
}

/// Bagian [line] di dalam lingkaran, sebagai potongan yang bersambung.
List<List<GroundPoint>> clipToCircle(List<GroundPoint> line, GroundPoint center, double radius) {
  final out = <List<GroundPoint>>[];
  var open = false;
  for (var i = 1; i < line.length; i++) {
    final a = line[i - 1], b = line[i];
    final dx = b.east - a.east, dy = b.north - a.north;
    final fx = a.east - center.east, fy = a.north - center.north;
    final qa = dx * dx + dy * dy;
    if (qa == 0) continue;
    final qb = fx * dx + fy * dy, qc = fx * fx + fy * fy - radius * radius;
    final disc = qb * qb - qa * qc;
    if (disc <= 0) {
      open = false;
      continue;
    }
    final root = math.sqrt(disc);
    final t0 = math.max(0.0, (-qb - root) / qa), t1 = math.min(1.0, (-qb + root) / qa);
    if (t1 <= t0) {
      open = false;
      continue;
    }
    GroundPoint at(double t) => GroundPoint(a.east + dx * t, a.north + dy * t);
    if (!open || t0 > 0) out.add([at(t0)]);
    out.last.add(at(t1));
    open = t1 == 1.0;
  }
  return out;
}

/// Jarak ke bagian terdekat, dan titik label. Label garis minimal [_labelFrom] meter di depan: tepat di
/// kaki user label tidak masuk layar.
const _labelFrom = 5.0;

(double, List<GroundPoint>) _anchors(List<List<GroundPoint>> parts, GroundPoint from, FieldShape shape) {
  if (shape == FieldShape.point) {
    final points = [for (final p in parts) p.first]
      ..sort((a, b) => groundDistance(from, a).compareTo(groundDistance(from, b)));
    return (groundDistance(from, points.first), points);
  }
  var nearest = double.infinity;
  GroundPoint? closest;
  final bySector = <int, (double, GroundPoint)>{};
  for (final part in parts) {
    for (var i = 1; i < part.length; i++) {
      final a = part[i - 1], b = part[i], length = groundDistance(a, b);
      if (length == 0) continue;
      final t = (((from.east - a.east) * (b.east - a.east) + (from.north - a.north) * (b.north - a.north)) /
              (length * length))
          .clamp(0.0, 1.0);
      final foot = GroundPoint(a.east + (b.east - a.east) * t, a.north + (b.north - a.north) * t);
      final d = groundDistance(from, foot);
      if (d < nearest) {
        nearest = d;
        closest = foot;
      }
      final steps = math.max(1, (length / 2).ceil());
      for (final p in [
        foot,
        for (var k = 0; k <= steps; k++)
          GroundPoint(a.east + (b.east - a.east) * k / steps, a.north + (b.north - a.north) * k / steps),
      ]) {
        final away = groundDistance(from, p);
        if (away < _labelFrom) continue;
        final sector = groundAzimuth(from, p) ~/ 45;
        final best = bySector[sector];
        if (best == null || away < best.$1) bySector[sector] = (away, p);
      }
    }
  }
  final sorted = bySector.values.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  return (nearest, sorted.isEmpty ? [closest!] : [for (final s in sorted) s.$2]);
}

/// Tinggi tiang penanda titik, dan tempat label di atas tanah.
const markerHeight = 1.3;
double labelHeight(FieldShape shape) => shape == FieldShape.point ? markerHeight + 0.1 : 0.2;

/// Titik jadi tiang dengan lingkaran di tanah; garis dan batas area jadi pita rebah.
List<ArMesh> buildRecordScene(List<NearbyFeature> features) => mergeByColor([
      for (final f in features)
        for (final part in f.parts)
          if (f.feature.shape == FieldShape.point) ...[
            _pole(part.first, _solid(f.feature.color)),
            _disc(part.first, 0.35, 0.01, AppTheme.textLight),
            _disc(part.first, 0.28, 0.02, _solid(f.feature.color)),
          ] else ...[
            ...buildRibbon(part, width: 0.36, color: AppTheme.textLight, fadeMeters: 0, chunkMeters: 200),
            for (final m
                in buildRibbon(part, width: 0.24, color: _solid(f.feature.color), fadeMeters: 0, chunkMeters: 200))
              _raised(m, 0.02),
          ],
    ]);

Color _solid(Color c) => c.withValues(alpha: 1);

ArMesh _raised(ArMesh m, double height) {
  for (var i = 1; i < m.positions.length; i += 3) {
    m.positions[i] = height;
  }
  return m;
}

ArMesh _disc(GroundPoint at, double radius, double height, Color color) {
  const sides = 16;
  final positions = <double>[at.east, height, -at.north];
  final indices = <int>[];
  for (var i = 0; i < sides; i++) {
    final a = i * 2 * math.pi / sides;
    positions.addAll([at.east + math.cos(a) * radius, height, -at.north - math.sin(a) * radius]);
    indices.addAll([0, i + 1, (i + 1) % sides + 1]);
  }
  return ArMesh(positions: Float32List.fromList(positions), indices: Int32List.fromList(indices), color: color);
}

/// Tiang persegi; sisi luarnya menghadap keluar, karena sisi belakang tidak digambar di iPhone.
ArMesh _pole(GroundPoint at, Color color) {
  const h = 0.04, x = [h, h, -h, -h], z = [h, -h, -h, h]; // berlawanan jarum jam dari atas
  final positions = <double>[
    for (final y in [0.0, markerHeight])
      for (var i = 0; i < 4; i++) ...[at.east + x[i], y, -at.north + z[i]],
  ];
  final indices = <int>[
    for (var i = 0; i < 4; i++) ...[i, (i + 1) % 4, (i + 1) % 4 + 4, i, (i + 1) % 4 + 4, i + 4],
    4, 5, 6, 4, 6, 7,
  ];
  return ArMesh(positions: Float32List.fromList(positions), indices: Int32List.fromList(indices), color: color);
}

/// Label yang bertumpuk di layar: yang terdekat mewakili sisanya.
class LabelGroup {
  LabelGroup(this.lead, this.anchor, this.members);

  final NearbyFeature lead;

  /// Tempat label ini berdiri.
  final GroundPoint anchor;
  final List<NearbyFeature> members;
}

/// Gabungkan label yang kotaknya bersinggungan. [features] urut dari yang terdekat; [place] memberi
/// posisi label di layar, atau null bila titik itu tidak terlihat.
List<LabelGroup> groupLabels(List<NearbyFeature> features, Offset? Function(NearbyFeature f, GroundPoint at) place,
    {required Size label}) {
  final groups = <LabelGroup>[], at = <Offset>[];
  for (final f in features) {
    for (final anchor in f.anchors) {
      final p = place(f, anchor);
      if (p == null) continue;
      final i = at.indexWhere((q) => (q.dx - p.dx).abs() < label.width && (q.dy - p.dy).abs() < label.height);
      if (i >= 0) {
        groups[i].members.add(f);
      } else if (groups.length < maxLabels) {
        groups.add(LabelGroup(f, anchor, [f]));
        at.add(p);
      }
      break;
    }
  }
  return groups;
}
