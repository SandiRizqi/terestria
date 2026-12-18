import 'package:flutter/material.dart';

import 'app_theme.dart';

/// AppBar terang untuk halaman project (template): latar warna halaman, ikon
/// dan judul gelap.
///
/// Tema app memasang `iconTheme` dan `titleTextStyle` putih secara eksplisit
/// untuk AppBar hijau. Keduanya mengalahkan `foregroundColor`, jadi warna
/// ikon kembali/aksi/menu dan judul harus ditimpa di sini — tanpa itu
/// tombolnya putih di atas latar terang (tidak terlihat).
AppBar lightAppBar({
  Widget? leading,
  Widget? title,
  List<Widget>? actions,
  double? titleSpacing,
  double? leadingWidth,
}) {
  final iconTheme = IconThemeData(color: AppTheme.textPrimary);
  return AppBar(
    backgroundColor: AppTheme.scaffoldBackground,
    foregroundColor: AppTheme.textPrimary,
    surfaceTintColor: Colors.transparent,
    systemOverlayStyle: AppTheme.statusBarStyle,
    elevation: 0,
    scrolledUnderElevation: 0,
    iconTheme: iconTheme,
    actionsIconTheme: iconTheme,
    leading: leading,
    leadingWidth: leadingWidth,
    // Digabung dengan gaya AppBar tema, supaya font judul sama dengan isi halaman.
    title: title == null
        ? null
        : DefaultTextStyle.merge(
            style: TextStyle(
              color: AppTheme.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
            child: title,
          ),
    actions: actions,
    titleSpacing: titleSpacing,
  );
}
