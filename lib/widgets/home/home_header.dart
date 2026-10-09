import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';

/// Header beranda gaya template (latar terang): sapaan, nama, tagline,
/// aksi (indikator koneksi, menu ⋮), dan avatar inisial → profil.
class HomeHeader extends StatelessWidget {
  final String greeting;
  final String name;
  final String initials;
  final VoidCallback onAvatarTap;
  final List<Widget> actions;

  const HomeHeader({
    super.key,
    required this.greeting,
    required this.name,
    required this.initials,
    required this.onAvatarTap,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 24,
                  height: 1.15,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.textPrimary,
                ),
              ),
              const SizedBox(height: 2),
              const Text(
                'Agricultural & Environmental Mapping',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
              ),
            ],
          ),
        ),
        ...actions,
        const SizedBox(width: 4),
        Semantics(
          button: true,
          label: 'Profile',
          child: GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              onAvatarTap();
            },
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: AppTheme.primaryGreen,
                shape: BoxShape.circle,
              ),
              child: Text(
                initials,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
