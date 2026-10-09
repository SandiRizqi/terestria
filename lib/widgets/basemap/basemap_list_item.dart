import 'package:flutter/material.dart';
import '../../models/basemap_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Kartu basemap (template "Basemaps"): ubin ikon, nama, "tipe · zoom",
/// URL / progres / pesan gagal, dan lencana atau menu ⋮ di kanan.
class BasemapListItem extends StatelessWidget {
  final Basemap basemap;
  final bool isSelected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const BasemapListItem({
    super.key,
    required this.basemap,
    required this.isSelected,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  bool get _isBuiltin => basemap.type == BasemapType.builtin;

  @override
  Widget build(BuildContext context) {
    final isPdf = basemap.type == BasemapType.pdf;

    return TemplateCard(
      selected: isSelected,
      // GeoPDF yang belum siap tidak bisa dipilih.
      onTap: basemap.isPdfReady || !isPdf ? onTap : null,
      child: Row(
        children: [
          _buildIcon(),
          const SizedBox(width: 14),
          Expanded(child: _buildContent()),
          const SizedBox(width: 8),
          _buildTrailing(context),
        ],
      ),
    );
  }

  Widget _buildIcon() {
    if (isSelected) {
      return const IconTile(
          icon: Icons.map_rounded, color: AppTheme.primaryGreen, filled: true);
    }
    if (basemap.isPdfProcessing) {
      return const IconTile(
          icon: Icons.hourglass_empty_rounded, color: AppTheme.warningColor);
    }
    if (basemap.isPdfFailed) {
      return const IconTile(
          icon: Icons.error_outline_rounded, color: AppTheme.errorColor);
    }
    return IconTile(
      icon: basemap.isPdfBasemap
          ? Icons.picture_as_pdf_rounded
          : Icons.map_rounded,
      color: AppTheme.primaryGreen,
    );
  }

  /// "Built-in · zoom 0–19", "Custom TMS · zoom 3–20", "PDF map · zoom …";
  /// saat diproses/gagal cukup jenisnya.
  String _subtitle() {
    final zoom = 'zoom ${basemap.minZoom}–${basemap.maxZoom}';
    if (_isBuiltin) return 'Built-in · $zoom';
    if (basemap.isPdfProcessing) return 'PDF map · processing';
    if (basemap.isPdfFailed) return 'PDF map';
    if (basemap.isPdfBasemap) return 'PDF map · $zoom';
    return 'Custom TMS · $zoom';
  }

  Widget _buildContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          basemap.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          _subtitle(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
        ),
        if (basemap.isPdfProcessing) ...[
          const SizedBox(height: 8),
          _buildProgressBar(),
        ] else if (basemap.isPdfFailed) ...[
          const SizedBox(height: 4),
          Text(
            basemap.processingMessage ?? 'Processing failed',
            style: const TextStyle(fontSize: 12, color: AppTheme.errorColor),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ] else if (!_isBuiltin && basemap.urlTemplate.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            basemap.urlTemplate,
            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  Widget _buildProgressBar() {
    final progress = basemap.processingProgress ?? 0.0;
    final message = basemap.processingMessage ?? 'Processing...';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LinearProgressIndicator(
          value: progress > 0 ? progress : null,
          minHeight: 5,
          borderRadius: BorderRadius.circular(3),
          backgroundColor: Colors.grey[200],
          valueColor:
              const AlwaysStoppedAnimation<Color>(AppTheme.warningColor),
        ),
        const SizedBox(height: 4),
        Text(
          message,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppTheme.textSecondary,
            fontStyle: FontStyle.italic,
          ),
        ),
      ],
    );
  }

  /// Aktif → "Active"; diproses → persen (atau putaran); gagal → "Failed"
  /// + menu; lainnya (bukan bawaan) → menu Edit (TMS) / Delete.
  Widget _buildTrailing(BuildContext context) {
    if (isSelected) {
      return const StatusPill(
          label: 'Active', color: AppTheme.primaryGreen, filled: true);
    }
    if (basemap.isPdfProcessing) {
      final progress = basemap.processingProgress ?? 0.0;
      return progress > 0
          ? StatusPill(
              label: '${(progress * 100).round()}%',
              color: AppTheme.warningColor)
          : const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2),
            );
    }
    if (_isBuiltin) return const SizedBox.shrink();

    final menu = PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert),
      onSelected: (value) {
        if (value == 'edit' && onEdit != null) onEdit!();
        if (value == 'delete' && onDelete != null) onDelete!();
      },
      itemBuilder: (context) => [
        if (!basemap.isPdfBasemap)
          const PopupMenuItem(
            value: 'edit',
            child: Row(
              children: [
                Icon(Icons.edit, size: 20),
                SizedBox(width: 12),
                Text('Edit'),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete, size: 20, color: AppTheme.errorColor),
              SizedBox(width: 12),
              Text('Delete', style: TextStyle(color: AppTheme.errorColor)),
            ],
          ),
        ),
      ],
    );

    if (basemap.isPdfFailed) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const StatusPill(label: 'Failed', color: AppTheme.errorColor),
          menu,
        ],
      );
    }
    return menu;
  }
}
