import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../theme/light_app_bar.dart';

/// Komponen bersama gaya template (latar terang, kartu putih radius 18, ubin
/// ikon, lencana pil). Warna hanya dari [AppTheme].

const _tileRadius = 14.0;
const _cardRadius = 18.0;

/// Latar ubin tombol (kembali, tutup, aksi AppBar): hijau app sangat tipis.
Color get templateTileColor =>
    AppTheme.primaryText.withValues(alpha: AppTheme.isDark ? 0.14 : 0.08);

/// Tombol ubin 44×44 untuk kembali, tutup, atau aksi di AppBar terang.
class TileIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  const TileIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: templateTileColor,
        borderRadius: BorderRadius.circular(_tileRadius),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(_tileRadius),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, size: 24, color: AppTheme.textPrimary),
          ),
        ),
      ),
    );
  }
}

/// AppBar terang template: tombol ubin kembali (atau tutup, untuk layar penuh
/// dari dialog) + judul tebal. [onLeading] null = tutup layar ini. [titleWidget] menggantikan
/// teks judul bila nama halamannya sudah ada di badan halaman.
AppBar templateAppBar(
  BuildContext context, {
  required String title,
  Widget? titleWidget,
  bool close = false,
  VoidCallback? onLeading,
  List<Widget>? actions,
}) {
  final localizations = MaterialLocalizations.of(context);
  return lightAppBar(
    leadingWidth: 68,
    titleSpacing: 4,
    leading: Padding(
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Center(
        child: TileIconButton(
          icon: close ? Icons.close_rounded : Icons.chevron_left_rounded,
          tooltip: close
              ? localizations.closeButtonTooltip
              : localizations.backButtonTooltip,
          onPressed: onLeading ?? () => Navigator.of(context).maybePop(),
        ),
      ),
    ),
    // Judul pendek mengecil sedikit di HP sempit alih-alih terpotong ("Cache Manag…").
    title: titleWidget ??
        (title.length <= 24
            ? FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(title))
            : Text(title)),
    actions: actions,
  );
}

/// Membatasi lebar isi halaman di tablet/lanskap dan menengahkannya, supaya baris dan form
/// tidak melar selebar layar. Di HP tidak berpengaruh.
class ContentWidth extends StatelessWidget {
  static const maxWidth = 840.0;

  final Widget child;
  const ContentWidth({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxWidth),
          child: SizedBox.expand(child: child),
        ),
      );
}

/// Lencana pil. [filled]: latar warna penuh + teks putih (mis. "Active");
/// selain itu latar pudar + teks warna yang digelapkan.
class StatusPill extends StatelessWidget {
  final String label;
  final Color color;
  final bool filled;

  const StatusPill({
    super.key,
    required this.label,
    required this.color,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        maxLines: 1,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: filled ? Colors.white : AppTheme.readable(color),
        ),
      ),
    );
  }
}

/// Kartu putih radius 18. [selected]: garis hijau 2 px (di
/// `foregroundDecoration`, jadi isi tidak bergeser).
class TemplateCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final bool selected;
  final EdgeInsetsGeometry padding;

  const TemplateCard({
    super.key,
    required this.child,
    this.onTap,
    this.selected = false,
    this.padding = const EdgeInsets.all(14),
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(_cardRadius);
    return Material(
      color: AppTheme.cardBackground,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          padding: padding,
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: selected
                ? Border.all(color: AppTheme.primaryGreen, width: 2)
                : Border.all(color: AppTheme.borderColor),
          ),
          child: child,
        ),
      ),
    );
  }
}

/// Ubin ikon persegi membulat di kiri kartu. [filled]: latar warna + ikon
/// putih (mis. basemap aktif).
class IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final bool filled;
  final double size;

  const IconTile({
    super.key,
    required this.icon,
    required this.color,
    this.filled = false,
    this.size = 52,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(_tileRadius),
      ),
      child: Icon(icon, size: size * 0.46, 
          color: filled
              ? Colors.white
              : AppTheme.isDark
                  ? AppTheme.readable(color)
                  : color),
    );
  }
}

/// Inisial avatar: dua huruf dari nama atau username ("dewi.sartika" → DS).
String initialsOf(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'[\s._\-]+'))
      .where((p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first[0].toUpperCase();
  return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
}

/// Avatar bulat berisi inisial.
class InitialsAvatar extends StatelessWidget {
  final String name;
  final Color color;
  final double size;

  const InitialsAvatar({
    super.key,
    required this.name,
    this.color = AppTheme.primaryGreen,
    this.size = 46,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Text(
        initialsOf(name),
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w800,
          color: AppTheme.readable(color),
        ),
      ),
    );
  }
}

/// Label kecil di atas isian ("Project Name", "Geometry Type").
class FormSectionLabel extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const FormSectionLabel(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Kartu template pembungkus beberapa tile (mis. bagian Settings): putih,
/// radius 18, garis tipis. Berupa `Material` sehingga riak sentuh
/// `ListTile` terlihat dan sudut terpotong rapi.
class TemplateGroupCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry? padding;

  const TemplateGroupCard({
    super.key,
    required this.child,
    this.margin = EdgeInsets.zero,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: margin,
      child: Material(
        color: AppTheme.cardBackground,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(_cardRadius),
          side: BorderSide(color: AppTheme.borderColor),
        ),
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}

/// Judul kelompok kecil berhuruf kapital abu ("ACCOUNT", "BASIC", …).
class TemplateSectionLabel extends StatelessWidget {
  final String text;
  final EdgeInsetsGeometry padding;

  const TemplateSectionLabel(
    this.text, {
    super.key,
    this.padding = const EdgeInsets.fromLTRB(20, 0, 20, 10),
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
            color: AppTheme.textSecondary,
          ),
        ),
      );
}

/// Kotak cari gaya template: putih, radius 14, ikon cari, tombol hapus saat
/// berisi. [onClear] dipanggil setelah teks dikosongkan.
class TemplateSearchField extends StatelessWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onClear;

  const TemplateSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: AppTheme.borderColor),
    );
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) => TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: hintText,
          prefixIcon:
              Icon(Icons.search_rounded, color: AppTheme.textSecondary),
          suffixIcon: value.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close_rounded, size: 20),
                  onPressed: () {
                    controller.clear();
                    onClear?.call();
                  },
                ),
          filled: true,
          fillColor: AppTheme.cardBackground,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide:
                const BorderSide(color: AppTheme.primaryGreen, width: 2),
          ),
        ),
      ),
    );
  }
}
