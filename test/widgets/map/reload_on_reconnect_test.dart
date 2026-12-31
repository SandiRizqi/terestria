import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/widgets/map/reload_on_reconnect.dart';

class _Layer extends StatefulWidget {
  final VoidCallback onStart;
  const _Layer(this.onStart);
  @override
  State<_Layer> createState() => _LayerState();
}

class _LayerState extends State<_Layer> {
  @override
  void initState() {
    super.initState();
    widget.onStart();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('sinyal kembali → layer peta dibuat ulang; sinyal hilang tidak', (tester) async {
    final online = StreamController<bool>.broadcast();
    addTearDown(online.close);
    var starts = 0;
    await tester.pumpWidget(ReloadOnReconnect(
        onlineChanges: online.stream, builder: () => _Layer(() => starts++)));
    expect(starts, 1);
    online.add(false);
    await tester.pump();
    await tester.pump();
    expect(starts, 1);
    online.add(true);
    await tester.pump();
    await tester.pump();
    expect(starts, 2);
  });

  testWidgets('tanpa sinyal ada penjelasan, hilang saat sinyal kembali', (tester) async {
    final online = StreamController<bool>.broadcast();
    addTearDown(online.close);
    await tester.pumpWidget(MaterialApp(
        home: Center(child: SizedBox(width: 200, child: OfflineMapNotice(onlineChanges: online.stream, offline: false)))));
    final notice = find.textContaining('No signal');
    expect(notice, findsNothing);
    online.add(false);
    await tester.pump();
    await tester.pump();
    expect(notice, findsOneWidget);
    expect(tester.takeException(), isNull);
    online.add(true);
    await tester.pump();
    await tester.pump();
    expect(notice, findsNothing);
  });
}
