import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Bagian bersama semua modal, supaya judul, jarak, dan sudutnya sama. Jarak ke tepi layar dan
/// gaya huruf dialog diatur di `dialogTheme` [AppTheme].

const double modalPadding = 16;

/// Sudut atas bottom sheet yang menggambar latarnya sendiri (sama dengan `bottomSheetTheme`).
const sheetBorderRadius =
    BorderRadius.vertical(top: Radius.circular(AppTheme.borderRadiusLarge));

/// [AlertDialog] ringkas. [icon] di samping judul, bukan di atasnya, sehingga isi mendapat lebih
/// banyak tempat dan judul panjang turun baris.
class AppAlertDialog extends AlertDialog {
  AppAlertDialog({
    super.key,
    Widget? icon,
    Widget? title,
    super.content,
    super.actions,
    super.scrollable,
    super.actionsAlignment,
    super.actionsOverflowButtonSpacing = 6,
    super.insetPadding,
    EdgeInsetsGeometry? contentPadding,
  }) : super(
          title: icon == null || title == null
              ? title ?? icon
              : Row(children: [
                  IconTheme.merge(data: const IconThemeData(size: 22), child: icon),
                  const SizedBox(width: 10),
                  Expanded(child: title),
                ]),
          titlePadding: const EdgeInsets.fromLTRB(modalPadding, 14, modalPadding, 0),
          contentPadding: contentPadding ??
              EdgeInsets.fromLTRB(modalPadding, title == null ? modalPadding : 10, modalPadding,
                  actions == null ? modalPadding : 8),
        );
}

/// Kepala berwarna untuk dialog besar: ikon, judul, keterangan, dan tombol tutup.
class AppDialogHeader extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;

  /// Null: tombol tutup disembunyikan.
  final VoidCallback? onClose;

  const AppDialogHeader(
      {super.key, required this.icon, required this.title, this.subtitle, required this.onClose});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(modalPadding, 10, 4, 10),
        decoration: BoxDecoration(gradient: AppTheme.primaryGradient),
        child: Row(
          children: [
            Icon(icon, color: Colors.white, size: 22),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          height: 1.25,
                          fontWeight: FontWeight.w700)),
                  if (subtitle != null)
                    Text(subtitle!, style: const TextStyle(color: Colors.white, fontSize: 13)),
                ],
              ),
            ),
            if (onClose != null)
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, color: Colors.white),
                onPressed: onClose,
              )
            else
              const SizedBox(width: 12, height: 48),
          ],
        ),
      );
}

/// Pegangan bottom sheet.
class SheetHandle extends StatelessWidget {
  const SheetHandle({super.key});

  @override
  Widget build(BuildContext context) => Center(
        heightFactor: 1,
        child: Container(
          margin: const EdgeInsets.only(top: 10, bottom: 6),
          width: 40,
          height: 4,
          decoration: BoxDecoration(
              color: AppTheme.borderColor, borderRadius: BorderRadius.circular(2)),
        ),
      );
}

/// Pegangan dan judul bottom sheet. [padding] nol bila isi sheet sudah diberi jarak tepi.
class SheetHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final IconData? icon;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const SheetHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.padding = const EdgeInsets.symmetric(horizontal: modalPadding),
  });

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SheetHandle(),
          Padding(
            padding: padding,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 40),
              child: Row(
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 22, color: AppTheme.primaryText),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textPrimary)),
                        if (subtitle != null)
                          Text(subtitle!,
                              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[const SizedBox(width: 8), trailing!],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      );
}
