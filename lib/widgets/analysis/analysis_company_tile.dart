import 'package:flutter/material.dart';
import '../../models/analysis/analysis_company_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Baris satu Project/PT pada daftar sebuah Jenis Analisis.
class AnalysisCompanyTile extends StatelessWidget {
  final AnalysisCompany company;
  final VoidCallback? onTap;

  const AnalysisCompanyTile({super.key, required this.company, this.onTap});

  String _formatDate(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final updated = _formatDate(company.lastUpdated);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        onTap: onTap,
        child: Row(
          children: [
            const IconTile(
                icon: Icons.business_rounded,
                color: AppTheme.primaryBlue,
                size: 48),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    company.compName,
                    style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textPrimary),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    company.compGroup.isNotEmpty
                        ? '${company.compGroup} • ${company.fileCount} file${company.fileCount == 1 ? '' : 's'}'
                        : '${company.fileCount} file${company.fileCount == 1 ? '' : 's'}',
                    style: const TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                  if (updated.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Updated $updated',
                      style: const TextStyle(
                          fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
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
