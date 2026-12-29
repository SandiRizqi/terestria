import 'dart:typed_data';
import 'dart:ui';

/// Titik di bidang tanah: meter ke timur dan ke utara dari titik asal.
class GroundPoint {
  const GroundPoint(this.east, this.north);
  final double east, north;

  @override
  String toString() => '($east, $north)';
}

/// Segitiga satu warna untuk digambar native (tasks/spec-ar-view.md (LociMap) §5). Satuan meter,
/// x = timur, y = atas, z = selatan. Urutan titik berlawanan jarum jam dilihat dari sisi depan:
/// RealityKit tidak menggambar sisi belakang.
class ArMesh {
  const ArMesh({required this.positions, required this.indices, required this.color});

  /// x, y, z per titik.
  final Float32List positions;
  final Int32List indices;
  final Color color;

  Map<String, Object> toMap() => {'positions': positions, 'indices': indices, 'color': color.toARGB32()};
}
