import 'package:flutter/material.dart';

import '../../services/location_service_v2.dart';
import '../../theme/app_theme.dart';

/// Catatan di bawah pilihan Required Fix Quality: penjelasan biasa, atau
/// peringatan bila pilihan itu membuat Phone RTK tidak merekam.
class FixQualityNote extends StatelessWidget {
  const FixQualityNote(
      {super.key, required this.provider, required this.required});

  final LocationProvider provider;
  final FixQuality required;

  @override
  Widget build(BuildContext context) {
    final warning = phoneRtkQualityWarning(provider, required);
    final color = warning == null ? AppTheme.infoText : AppTheme.warningText;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: (warning == null ? AppTheme.primaryBlue : color)
            .withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(warning == null ? Icons.info_outline : Icons.warning_amber,
              size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              warning ??
                  'Points will only be recorded when fix quality meets this requirement',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}
