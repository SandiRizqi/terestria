import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Prosedur Phone RTK di layar Location Provider: langkah berurutan dengan
/// tanda selesai, agar user tahu apa yang harus dilakukan berikutnya.
class PhoneRtkSteps extends StatelessWidget {
  final bool phoneChecked;
  final bool accountSaved;

  /// null = belum dites pada kunjungan ini.
  final bool? connectionOk;

  const PhoneRtkSteps({
    super.key,
    required this.phoneChecked,
    required this.accountSaved,
    this.connectionOk,
  });

  @override
  Widget build(BuildContext context) {
    final steps = <(String, String, bool)>[
      (
        'Check this phone',
        'Outdoors with a clear view of the sky, tap "Check" below.',
        phoneChecked
      ),
      (
        'Enter your NTRIP account',
        'Use the NTRIP user name and password from InaCORS '
            '(nrtk.big.go.id). Keep the mountpoint on Automatic.',
        accountSaved
      ),
      (
        'Tap "Save and test connection"',
        'It must say that corrections are arriving. This needs internet.',
        connectionOk == true
      ),
      (
        'Tap the save icon at the top right',
        'Keep Required Fix Quality on "Corrected" so DGPS and Float positions '
            'can be used; Fix is a bonus on phones.',
        false
      ),
      (
        'Start in the open',
        'Hold the phone still, screen up, away from trees and buildings. '
            'Float usually comes within 1–3 minutes; accuracy keeps improving '
            'while you wait.',
        false
      ),
    ];
    final next = steps.indexWhere((s) => !s.$3);
    return TemplateGroupCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('How to use Phone RTK',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          for (final (i, (title, detail, done)) in steps.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 11,
                    backgroundColor: done || i == next
                        ? AppTheme.primaryGreen
                        : AppTheme.textSecondary,
                    child: done
                        ? const Icon(Icons.check, size: 14, color: Colors.white)
                        : Text('${i + 1}',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Colors.white)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: i == next
                                    ? FontWeight.w700
                                    : FontWeight.w600)),
                        Text(detail,
                            style: TextStyle(
                                fontSize: 12, color: AppTheme.textSecondary)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
