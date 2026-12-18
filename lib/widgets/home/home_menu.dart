import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/project_model.dart';
import '../../theme/app_theme.dart';
import '../tracking/active_tracking_panel.dart';

/// Judul kelompok menu beranda ("SURVEY", "TOOLS", …).
class HomeSectionLabel extends StatelessWidget {
  final String text;
  const HomeSectionLabel(this.text, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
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

/// Grid 4 kolom untuk satu kelompok menu (template beranda).
class HomeMenuGrid extends StatelessWidget {
  final List<Widget> children;
  const HomeMenuGrid({super.key, required this.children});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            // Hampir persegi di HP; di layar lebar tingginya berhenti supaya ikon dan label
            // tidak mengambang di ubin kosong.
            mainAxisExtent: math.min((constraints.maxWidth - 30) / 4 / 0.92, 108),
          ),
          children: children,
        ),
      );
}

/// Ubin menu (ikon + judul) dengan badge opsional. Keterangan tampil sebagai
/// tooltip. [highlighted]: menu utama, latar hijau dengan ikon & judul putih.
class HomeMenuCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final Color color;
  final VoidCallback onTap;
  final int? badge;
  final bool highlighted;

  const HomeMenuCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.color,
    required this.onTap,
    this.badge,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(18);
    return Tooltip(
      message: description,
      child: Material(
        color: highlighted ? AppTheme.primaryGreen : AppTheme.cardBackground,
        borderRadius: radius,
        child: InkWell(
          onTap: () {
            HapticFeedback.lightImpact();
            onTap();
          },
          borderRadius: radius,
          child: Container(
            foregroundDecoration: highlighted
                ? null
                : BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(color: AppTheme.borderColor),
                  ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
            // Skala turun bila teks sistem diperbesar (tak pernah overflow).
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: 76,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Icon(icon,
                            size: 28,
                            color: highlighted
                                ? Colors.white
                                : AppTheme.isDark
                                    ? AppTheme.readable(color)
                                    : color),
                        if (badge != null && badge! > 0)
                          Positioned(
                            top: -8,
                            right: -16,
                            child: Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: AppTheme.errorColor,
                                shape: BoxShape.circle,
                                border:
                                    Border.all(color: Colors.white, width: 2),
                              ),
                              child: Text(
                                badge! > 99 ? '99+' : badge.toString(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    // Label panjang ("Notifications") mengecil, tidak terpotong.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color:
                            highlighted ? Colors.white : AppTheme.textPrimary,
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                    ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Ubin "Tracking" (seperti LociMap): membuka panel Tracking Aktif; Open di
/// panel menutup panel lalu memanggil [onOpenProject] (beranda membuka peta
/// koleksi data project itu).
class TrackingMenuCard extends StatelessWidget {
  final void Function(Project) onOpenProject;
  const TrackingMenuCard({super.key, required this.onOpenProject});

  @override
  Widget build(BuildContext context) => HomeMenuCard(
        icon: Icons.timeline_rounded,
        title: 'Tracking',
        description: 'Active tracks',
        color: AppTheme.primaryGreen,
        onTap: () =>
            showActiveTrackingPanel(context, onOpenProject: onOpenProject),
      );
}
