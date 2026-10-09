import 'package:flutter/material.dart';
import '../../models/analysis/analysis_file_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Baris satu File dalam sebuah project analisis, dengan aksi "Add as Basemap"
/// untuk file PDF georeference.
class AnalysisFileTile extends StatelessWidget {
  final AnalysisFile file;

  /// Dipanggil saat user menekan "Add as Basemap". Null → aksi dinonaktifkan.
  final VoidCallback? onAddAsBasemap;

  /// Dipanggil saat user menekan "Share" (bagikan PDF ke WA/app lain).
  /// Null → aksi dinonaktifkan.
  final VoidCallback? onShare;

  const AnalysisFileTile({
    super.key,
    required this.file,
    this.onAddAsBasemap,
    this.onShare,
  });

  String _formatDate(DateTime? date) {
    if (date == null) return '';
    final local = date.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.day)}/${two(local.month)}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final created = _formatDate(file.createdAt);
    final subtitleParts = <String>[
      file.fileSizeLabel,
      if (created.isNotEmpty) created,
    ];

    final buttonShape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconTile(
                    icon: Icons.picture_as_pdf_rounded,
                    color: AppTheme.errorColor,
                    size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        file.title,
                        style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.textPrimary),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          if (file.blockCode.isNotEmpty) ...[
                            _BlockChip(code: file.blockCode),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              subtitleParts.join(' • '),
                              style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.textSecondary),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (file.isPdf) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onAddAsBasemap,
                      icon: const Icon(Icons.add_location_alt_outlined,
                          size: 18),
                      label: const Text('Add as Basemap'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppTheme.primaryGreen,
                        side: const BorderSide(color: AppTheme.primaryGreen),
                        minimumSize: const Size(0, 44),
                        shape: buttonShape,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: onShare,
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Share'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppTheme.textPrimary,
                      side: BorderSide(color: Colors.grey.shade300),
                      minimumSize: const Size(0, 44),
                      shape: buttonShape,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BlockChip extends StatelessWidget {
  final String code;

  const _BlockChip({required this.code});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: AppTheme.primaryGreen.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        code,
        style: const TextStyle(
          fontSize: 11,
          color: AppTheme.darkGreen,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
