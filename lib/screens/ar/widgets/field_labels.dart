import 'package:flutter/material.dart';

import '../../../services/ar/record_scene.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/modal_parts.dart';

/// Jarak ke objek, per meter: di sini user mencari pohon atau patok tertentu.
String fieldDistance(double meters) => meters < 1 ? 'less than 1 m' : '${meters.round()} m';

/// Label record di atas gambar kamera. Fitur layer tidak punya detail, jadi labelnya bukan tombol.
class FieldLabel extends StatelessWidget {
  const FieldLabel({super.key, required this.group, required this.meters, this.onTap});

  static const maxWidth = 168.0;

  /// Perkiraan ukuran untuk menggabungkan label yang bertumpuk.
  static Size sizeFor(TextScaler scaler) => Size(maxWidth, 14 + scaler.scale(14) * 1.25 + scaler.scale(13) * 1.25);

  final LabelGroup group;
  final double meters;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final f = group.lead.feature, more = group.members.length - 1;
    final distance = fieldDistance(meters);
    return Semantics(
      container: true,
      button: onTap != null,
      onTap: onTap,
      excludeSemantics: true,
      label: more == 0 ? '${f.name}, $distance' : '${f.name} and $more more, $distance',
      child: Material(
        color: AppTheme.inkFill,
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48, minWidth: 48, maxWidth: maxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                FieldDot(color: f.color),
                const SizedBox(width: 8),
                Flexible(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                color: AppTheme.textLight, fontSize: 14, height: 1.25, fontWeight: FontWeight.w600)),
                        Text(more == 0 ? distance : '$distance, $more more',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppTheme.textLight, fontSize: 13, height: 1.25)),
                      ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Warna fitur di peta; tepi putih supaya terlihat di latar gelap.
class FieldDot extends StatelessWidget {
  const FieldDot({super.key, required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        width: 14,
        height: 14,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 1),
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
        ),
      );
}

/// Pilihan saat label mewakili beberapa fitur. Mengembalikan `source` record yang dipilih.
Future<Object?> showFieldFeatureSheet(BuildContext context, List<(NearbyFeature, double)> features) =>
    showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
          child: ListView(shrinkWrap: true, padding: const EdgeInsets.only(bottom: 12), children: [
            SheetHeader(title: '${features.length} features here'),
            for (final (f, meters) in features)
              ListTile(
                leading: FieldDot(color: f.feature.color),
                title: Text(f.feature.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(f.feature.source == null
                    ? '${fieldDistance(meters)}, map layer'
                    : fieldDistance(meters)),
                trailing: f.feature.source == null ? null : const Icon(Icons.chevron_right),
                onTap: f.feature.source == null ? null : () => Navigator.pop(context, f.feature.source),
              ),
          ]),
        ),
      ),
    );
