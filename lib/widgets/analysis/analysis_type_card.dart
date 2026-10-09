import 'package:flutter/material.dart';
import '../../models/analysis/analysis_type_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Kartu satu Jenis Analisis pada daftar Analysis Report.
class AnalysisTypeCard extends StatelessWidget {
  final AnalysisType type;
  final VoidCallback? onTap;

  const AnalysisTypeCard({super.key, required this.type, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        onTap: onTap,
        child: Row(
          children: [
            const IconTile(
                icon: Icons.analytics_rounded, color: AppTheme.primaryGreen),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    type.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  if (type.description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      type.description,
                      style: const TextStyle(
                          fontSize: 12.5, color: AppTheme.textSecondary),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(Icons.business_rounded,
                          size: 14, color: AppTheme.textSecondary),
                      const SizedBox(width: 4),
                      Text(
                        '${type.companyCount} PT',
                        style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded,
                color: AppTheme.textSecondary),
          ],
        ),
      ),
    );
  }
}
