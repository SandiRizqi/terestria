import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Satu isian record di dialog detail: nama field di atas, nilainya di bawah selebar dialog, jadi
/// nama atau nilai yang panjang tidak pecah menjadi kolom sempit.
class RecordFieldTile extends StatelessWidget {
  final String label;
  final String value;

  const RecordFieldTile({super.key, required this.label, required this.value});

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppTheme.inputBackground,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary)),
            Text(
              value.isEmpty ? '-' : value,
              style: TextStyle(
                  fontSize: 14,
                  height: 1.35,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textPrimary),
            ),
          ],
        ),
      );
}
