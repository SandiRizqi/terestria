import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Semua modal memakai kerangka `lib/widgets/common/modal_parts.dart`. Tanpa penjaga ini jarak,
/// judul, dan sudutnya pelan-pelan berbeda lagi antar layar.
void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('modal_parts.dart'));

  List<String> hits(RegExp pattern) => [
        for (final f in files)
          for (final (i, line) in f.readAsLinesSync().indexed)
            if (pattern.hasMatch(line)) '${f.path}:${i + 1}: ${line.trim()}',
      ];

  test('dialog memakai AppAlertDialog, bukan AlertDialog', () {
    expect(hits(RegExp(r'\bAlertDialog\(')), isEmpty);
  });

  test('sudut dan pegangan bottom sheet dari kerangka bersama', () {
    expect(hits(RegExp(r'BorderRadius\.vertical\(top: Radius\.circular\(2\d\)')), isEmpty);
    expect(hits(RegExp(r'showDragHandle: true')), isEmpty);
  });
}
