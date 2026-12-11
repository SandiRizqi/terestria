import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Prosedur Phone RTK di layar Location Provider: langkah berurutan dengan
/// tanda selesai, agar user tahu apa yang harus dilakukan berikutnya.
class PhoneRtkSteps extends StatelessWidget {
  final bool phoneChecked;

  /// Akun NTRIP diterima caster.
  final bool signedIn;

  const PhoneRtkSteps({
    super.key,
    required this.phoneChecked,
    required this.signedIn,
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
        'Sign in to your NTRIP account',
        'Use the NTRIP user name and password from InaCORS '
            '(nrtk.big.go.id). This needs internet. Keep the mountpoint on '
            'Automatic.',
        signedIn
      ),
      (
        'Tap the save icon at the top right',
        'Keep Required Fix Quality on "Any": the app uses Phone RTK or the '
            'phone\'s own GPS, whichever is more accurate.',
        false
      ),
      (
        'Start in the open',
        'Hold the phone still, screen up, away from trees and buildings. '
            'Float usually comes within 1–3 minutes and is good for about '
            '3–5 m. For better than that, use an RTK receiver.',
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
