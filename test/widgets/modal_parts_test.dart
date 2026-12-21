import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'package:geoform_app/widgets/common/modal_parts.dart';

/// Kerangka bersama semua modal: isi mendapat hampir selebar layar, judul panjang turun baris,
/// dan tidak ada yang meluap di layar sempit dengan huruf besar.
void main() {
  const title = 'Delete every record that is not on the server yet?';

  Future<void> open(WidgetTester tester, WidgetBuilder builder,
      {bool sheet = false, bool dark = false, double text = 1}) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(
      theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => sheet
              ? showModalBottomSheet<void>(context: context, builder: builder)
              : showDialog<void>(context: context, builder: builder),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  AppAlertDialog dialog(BuildContext context) => AppAlertDialog(
        icon: const Icon(Icons.delete_outline),
        title: const Text(title),
        content: const SizedBox(width: double.maxFinite, child: Text('Body')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () {}, child: const Text('Delete records')),
        ],
      );

  for (final dark in [false, true]) {
    testWidgets('dialog memakai lebar layar, tema ${dark ? 'gelap' : 'terang'}', (tester) async {
      await open(tester, dialog, dark: dark);
      final box = tester.getRect(find
          .descendant(of: find.byType(AppAlertDialog), matching: find.byType(Material))
          .first);
      expect(box.left, 16);
      expect(box.right, 344);
      final body = tester.getRect(find
          .ancestor(of: find.text('Body'), matching: find.byType(SizedBox))
          .first);
      expect(body.width, 328 - 2 * modalPadding);
      // Ikon di samping judul, bukan di atasnya.
      final icon = tester.getRect(find.byIcon(Icons.delete_outline));
      final text = tester.getRect(find.text(title));
      expect(icon.right, lessThan(text.left));
    });
  }

  testWidgets('judul panjang dan huruf besar tidak meluap', (tester) async {
    await open(tester, dialog, text: 1.8);
    expect(tester.widget<Text>(find.text(title)).maxLines, isNull);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await open(
        tester,
        (context) => SheetHeader(
            icon: Icons.layers_outlined,
            title: title,
            subtitle: title,
            trailing: TextButton(onPressed: () {}, child: const Text('Done'))),
        sheet: true,
        text: 1.8);
    expect(find.byType(SheetHandle), findsOneWidget);
  });

  testWidgets('kepala dialog besar: tutup hanya bila boleh', (tester) async {
    await open(
        tester,
        (_) => const Dialog(
            child: AppDialogHeader(icon: Icons.download, title: title, onClose: null)));
    expect(find.byIcon(Icons.close), findsNothing);
  });
}
