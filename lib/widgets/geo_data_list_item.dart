import 'package:flutter/material.dart';
import 'package:geoform_app/theme/app_theme.dart';
import 'dart:io';
import '../models/geo_data_model.dart';
import '../models/project_model.dart';
import '../utils/record_title.dart';

class GeoDataListItem extends StatelessWidget {
  final GeoData geoData;
  final GeometryType geometryType;
  final VoidCallback? onDelete; // Nullable - null jika tidak bisa delete
  final VoidCallback? onEdit; // Nullable - null jika tidak bisa edit
  final VoidCallback onTap; // Di mode pilih: centang/lepas record
  final Project? project;

  /// Tekan lama: masuk mode pilih.
  final VoidCallback? onLongPress;

  /// Mode pilih: checkbox di pojok kiri atas, tombol edit/hapus disembunyikan.
  final bool selectionMode;
  final bool selected;

  const GeoDataListItem({
    Key? key,
    required this.geoData,
    required this.geometryType,
    this.onDelete, // Optional
    this.onEdit, // Optional
    required this.onTap,
    this.project,
    this.onLongPress,
    this.selectionMode = false,
    this.selected = false,
  }) : super(key: key);

  /// Tinggi ubin grid selebar [width] yang memuat isi terbanyak (foto atau alasan gagal,
  /// lencana yang turun baris) pada ukuran huruf sistem [scaler].
  static double tileHeight(double width, TextScaler scaler,
      {bool withActions = false}) {
    final text = scaler.scale(1);
    final withError = 5 + 197 * text;
    final withPhoto = width * 9 / 16 + 40 + 118 * text;
    return (withError > withPhoto ? withError : withPhoto) +
        (withActions ? 45 : 0);
  }

  @override
  Widget build(BuildContext context) {
    // Debug log untuk melihat status button
    //print('📋 Rendering GeoDataListItem:');
    //print('   ID: ${geoData.id}');
    //print('   CollectedBy: ${geoData.collectedBy}');
    //print('   onEdit: ${onEdit != null ? "enabled" : "disabled"}');
    //print('   onDelete: ${onDelete != null ? "enabled" : "disabled"}');
    
    IconData icon;
    Color color;

    switch (geometryType) {
      case GeometryType.point:
        icon = Icons.location_on;
        color = const Color(0xFFEF4444);
        break;
      case GeometryType.line:
        icon = Icons.timeline;
        color = const Color(0xFF3B82F6);
        break;
      case GeometryType.polygon:
        icon = Icons.pentagon_outlined;
        color =  AppTheme.primaryColor;
        break;
    }

    final photoPath = _getPhotoPath();
    final hasPhoto = photoPath != null && photoPath.isNotEmpty;
    // Alasan push terakhir gagal (mis. project nonaktif) — hanya selama
    // record belum tersinkron.
    final syncError = geoData.isSynced ? null : geoData.lastSyncError;

    final card = Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: selectionMode && selected
            ? const BorderSide(color: AppTheme.primaryGreen, width: 2)
            : BorderSide(color: AppTheme.borderColor),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Photo Header (if available)
            if (hasPhoto)
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.file(
                        File(photoPath),
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            color: AppTheme.borderColor,
                            child: Icon(
                              Icons.broken_image,
                              size: 48,
                              color: AppTheme.textSecondary,
                            ),
                          );
                        },
                      ),
                      // Tile berfoto sempit: alasan gagal ditaruh di atas foto
                      // (tak menambah tinggi kartu).
                      if (syncError != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _SyncErrorStrip(message: syncError),
                        ),
                    ],
                  ),
                ),
              ),
            
            // Content
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _getTitle(),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.textPrimary,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _formatDate(geoData.createdAt),
                                style: TextStyle(
                                  color: AppTheme.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Badges row - scalable and wrap
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        _buildInfoChip(
                          Icons.my_location,
                          '${geoData.geometryStats.pointCount}',
                          color,
                        ),
                        if (geoData.formData.isNotEmpty)
                          _buildInfoChip(
                            Icons.description_outlined,
                            '${geoData.formData.length}',
                            AppTheme.successText,
                          ),
                        _buildSyncStatusChip(),
                        if (geoData.collectedBy != null)
                          _buildCollectorChip(),
                      ],
                    ),
                    
                    if (syncError != null && !hasPhoto) ...[
                      const SizedBox(height: 8),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.error_outline_rounded,
                              size: 12, color: AppTheme.errorText),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              syncError,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.25,
                                color: AppTheme.errorText,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ] else if (geoData.formData.isNotEmpty && !hasPhoto) ...[
                      const SizedBox(height: 10),
                      Container(
                        height: 1,
                        color: AppTheme.borderColor,
                      ),
                      const SizedBox(height: 8),
                      // Just show the first field for compactness
                      ...geoData.formData.entries.where((entry) => !_isPhotoField(entry.key)).take(1).map((entry) {
                        return Text.rich(
                          TextSpan(children: [
                            TextSpan(
                              text: '${entry.key}: ',
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(
                                text: _formatFormValue(entry.key, entry.value)),
                          ]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textPrimary),
                        );
                      }),
                      if (_getNonPhotoFieldsCount() > 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '+ ${_getNonPhotoFieldsCount() - 1} more',
                            style: TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 11,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (!selectionMode && (onEdit != null || onDelete != null)) ...[
              Divider(height: 1, color: AppTheme.borderColor),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onEdit != null)
                    _buildActionButton(
                      icon: Icons.edit_rounded,
                      tooltip: 'Edit',
                      color: AppTheme.primaryText,
                      onTap: onEdit!,
                    ),
                  if (onDelete != null)
                    _buildActionButton(
                      icon: Icons.delete_outline_rounded,
                      tooltip: 'Delete',
                      color: AppTheme.errorText,
                      onTap: onDelete!,
                    ),
                  const SizedBox(width: 4),
                ],
              ),
            ],
          ],
        ),
      ),
    );

    if (!selectionMode) return card;
    return Stack(
      children: [
        Positioned.fill(child: card),
        Positioned(
          top: 6,
          left: 6,
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.cardBackground.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Checkbox(
              value: selected,
              activeColor: AppTheme.primaryGreen,
              visualDensity: VisualDensity.compact,
              onChanged: (_) => onTap(),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInfoChip(IconData icon, String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.2), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 3),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) =>
      IconButton(
        tooltip: tooltip,
        onPressed: onTap,
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        style: IconButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(icon, size: 20, color: color),
      );

  Widget _buildSyncStatusChip() {
    final isSynced = geoData.isSynced;
    final failed = !isSynced && geoData.lastSyncError != null;
    final color = isSynced
        ? AppTheme.successText
        : failed
            ? AppTheme.errorText
            : AppTheme.warningText;
    final icon = isSynced
        ? Icons.cloud_done
        : failed
            ? Icons.cloud_off
            : Icons.cloud_upload;
    final label = isSynced ? 'Synced' : (failed ? 'Failed' : 'Local');

    return _buildInfoChip(icon, label, color);
  }

  Widget _buildCollectorChip() => _buildInfoChip(
      Icons.person_outline, geoData.collectedBy!, AppTheme.textSecondary);

  String _getTitle() => recordTitle(geoData, project);

  String? _getPhotoPath() {
    // Look for photo fields in formData
    for (var entry in geoData.formData.entries) {
      if (_isPhotoField(entry.key) && entry.value != null) {
        // Handle List (new PhotoMetadata format or old string format)
        if (entry.value is List) {
          final photos = (entry.value as List).where((p) => p != null).toList();
          if (photos.isNotEmpty) {
            final firstPhoto = photos[0];
            
            // Handle PhotoMetadata format (Map)
            if (firstPhoto is Map) {
              final localPath = firstPhoto['localPath'];
              if (localPath != null && localPath.toString().isNotEmpty) {
                final pathStr = localPath.toString();
                if (File(pathStr).existsSync()) {
                  return pathStr;
                }
              }
            }
            // Handle old string format
            else if (firstPhoto is String && firstPhoto.isNotEmpty) {
              if (File(firstPhoto).existsSync()) {
                return firstPhoto;
              }
            }
          }
        }
        // Handle single string (old format)
        else if (entry.value is String) {
          final value = entry.value.toString();
          if (value.isNotEmpty && File(value).existsSync()) {
            return value;
          }
        }
      }
    }
    return null;
  }

  bool _isPhotoField(String fieldName) =>
      isPhotoFieldName(fieldName, project);

  int _getNonPhotoFieldsCount() {
    return geoData.formData.entries
        .where((entry) => !_isPhotoField(entry.key))
        .length;
  }

  /// Isian field project: terformat sesuai tipenya (`4 / 5`, `35.5 cm`,
  /// Yes/No, …). Isian lain: teks tanggal diringkas, selain itu apa adanya.
  String _formatFormValue(String fieldName, dynamic value) {
    if (projectField(fieldName, project) != null) {
      return recordValueText(fieldName, value, project);
    }
    if (value == null) return '';

    // Jika sudah DateTime langsung format
    if (value is DateTime) {
      return _formatDate(value);
    }

    // Jika string tapi bisa di-parse jadi DateTime
    if (value is String) {
      try {
        final parsed = DateTime.parse(value);
        return _formatDate(parsed);
      } catch (_) {
        // bukan tanggal valid → tampilkan apa adanya
        return value;
      }
    }

    // Default: tampilkan apa adanya
    return value.toString();
  }


  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}

/// Strip alasan gagal unggah di atas foto (tile berfoto).
class _SyncErrorStrip extends StatelessWidget {
  final String message;
  const _SyncErrorStrip({required this.message});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.red.shade800.withOpacity(0.88),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      child: Row(
        children: [
          const Icon(Icons.error_outline_rounded, size: 12, color: Colors.white),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  fontSize: 11, height: 1.2, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
