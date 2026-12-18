import 'package:flutter/material.dart';

/// Tumpukan tombol kontrol di sisi kanan peta sebagai SATU kolom ber-spacing,
/// di-anchor dari bawah. Menggantikan banyak `Positioned` dengan `bottom:`
/// hitung-hitungan yang bisa saling menumpuk di layar/ukuran berbeda.
///
/// [children] diberi urutan atas→bawah (item terakhir menempel paling bawah).
/// Bila total tinggi melebihi ruang, sisanya pindah ke kolom di sebelah kiri.
class MapControlsColumn extends StatelessWidget {
  final List<Widget> children;
  final double bottom;
  final double right;
  final double spacing;

  /// Batas atas kolom (agar tak menabrak app bar) — sisakan ruang dari atas.
  final double topInset;

  const MapControlsColumn({
    super.key,
    required this.children,
    this.bottom = 16,
    this.right = 16,
    this.spacing = 12,
    this.topInset = 96,
  });

  @override
  Widget build(BuildContext context) {
    final maxHeight =
        MediaQuery.of(context).size.height - bottom - topInset;

    // PENTING: JANGAN bungkus dengan SingleChildScrollView. Scrollable menyerap
    // sentuhan di SELURUH persegi viewport-nya (termasuk celah antar-tombol dan
    // ruang kosong di kiri tombol yang right-aligned), sehingga tap ke PETA di
    // belakang kolom ini tak sampai — terasa "terhalang komponen lain",
    // terutama saat toolbar measure melebarkan kolom.
    //
    // Wrap tidak hit-test ruang kosong (hanya tombol asli yang memblokir), jadi
    // tap di sela-sela tembus ke peta. Di layar pendek (lanskap) tombol pindah ke
    // kolom di kirinya; ukurannya tetap supaya mudah ditekan.
    final height = maxHeight > 0 ? maxHeight : 0.0;
    return Positioned(
      right: right,
      bottom: bottom,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height),
        child: Wrap(
          direction: Axis.vertical,
          // Mulai dari kanan bawah: ke atas, lalu kolom berikutnya ke kiri.
          verticalDirection: VerticalDirection.up,
          textDirection: TextDirection.rtl,
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children.reversed)
              Directionality(
                textDirection: Directionality.of(context),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: height),
                  child: FittedBox(fit: BoxFit.scaleDown, child: child),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
