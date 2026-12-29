import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/services/ar/ar_frame.dart';

/// Matriks view (kolom) kamera di [p] yang menghadap [azimuth] derajat searah jarum jam dari -Z.
Float64List viewAt(List<double> p, double azimuth) {
  final a = azimuth * math.pi / 180;
  final r = [math.cos(a), 0.0, math.sin(a)]; // kanan
  final b = [-math.sin(a), 0.0, math.cos(a)]; // belakang = -depan
  double dot(List<double> u) => u[0] * p[0] + u[1] * p[1] + u[2] * p[2];
  return Float64List.fromList([
    r[0], 0, b[0], 0, //
    r[1], 1, b[1], 0, //
    r[2], 0, b[2], 0, //
    -dot(r), -p[1], -dot(b), 1,
  ]);
}

Map<String, Object?> event({Float64List? view, String tracking = 'normal', String? issue, List<double>? planes}) => {
      'tracking': tracking,
      'issue': issue,
      'view': view ?? viewAt([0, 0, 0], 0),
      'projection': Float64List(16),
      'planes': Float64List.fromList(planes ?? const []),
      'fps': 59.6,
    };

void main() {
  test('membaca posisi dan arah kamera dari matriks view', () {
    final f = ArFrame.fromMap(event(view: viewAt([2, 1.5, -3], 90)))!;
    expect(f.cameraX, closeTo(2, 1e-9));
    expect(f.cameraY, closeTo(1.5, 1e-9));
    expect(f.cameraZ, closeTo(-3, 1e-9));
    expect(f.cameraAzimuth, closeTo(90, 1e-9));
    expect(f.fps, 59.6);
  });

  test('arah kamera 0 sampai 360', () {
    for (final a in [0.0, 45.0, 180.0, 270.0, 359.0]) {
      expect(ArFrame.fromMap(event(view: viewAt([0, 0, 0], a)))!.cameraAzimuth, closeTo(a, 1e-6));
    }
  });

  test('arah kamera null saat HP menghadap lurus ke bawah', () {
    // depan = (0,-1,0) → baris ketiga view = (0,1,0)
    final down = Float64List.fromList([1, 0, 0, 0, 0, 0, 1, 0, 0, -1, 0, 0, 0, 0, 0, 1]);
    expect(ArFrame.fromMap(event(view: down))!.cameraAzimuth, isNull);
  });

  test('status pelacakan dan penyebabnya', () {
    expect(ArFrame.fromMap(event())!.tracking, ArTracking.normal);
    final f = ArFrame.fromMap(event(tracking: 'limited', issue: 'light'))!;
    expect(f.tracking, ArTracking.limited);
    expect(f.issue, ArTrackingIssue.light);
    expect(ArFrame.fromMap(event(tracking: 'baru', issue: 'baru'))!.tracking, ArTracking.none);
    expect(ArFrame.fromMap(event(tracking: 'limited', issue: 'baru'))!.issue, ArTrackingIssue.other);
  });

  test('pesan yang rusak diabaikan, bukan menghentikan aliran', () {
    expect(ArFrame.fromMap({'tracking': 'normal'}), isNull);
    expect(ArFrame.fromMap(event(view: Float64List(3))), isNull);
  });

  group('tinggi tanah', () {
    test('bidang terluas di antara 0,5 dan 2,5 m di bawah kamera', () {
      final f = ArFrame.fromMap(event(view: viewAt([0, 0.2, 0], 0), planes: [
        -0.1, 9.0, // meja, terlalu dekat
        -1.3, 2.0,
        -1.4, 6.0,
        -5.0, 50.0, // terlalu dalam
        2.0, 30.0, // langit-langit
      ]))!;
      expect(f.groundY, -1.4);
    });
    test('null bila belum ada bidang yang cocok', () {
      expect(ArFrame.fromMap(event(planes: [0.5, 3.0]))!.groundY, isNull);
    });
  });
}
