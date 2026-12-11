import 'package:flutter/material.dart';

import '../../services/gps/ntrip_caster.dart';
import '../../theme/app_theme.dart';

/// Akun NTRIP yang sedang dipakai: siapa, diterima caster atau belum, dan
/// tombol periksa, ganti, keluar. Password tidak pernah ditampilkan.
class NtripAccountCard extends StatelessWidget {
  const NtripAccountCard({
    super.key,
    required this.profile,
    required this.account,
    required this.busy,
    required this.onCheck,
    required this.onSwitch,
    required this.onSignOut,
  });

  final NtripCasterProfile profile;
  final NtripAccount account;
  final bool busy;
  final VoidCallback onCheck;
  final VoidCallback onSwitch;
  final VoidCallback onSignOut;

  static String _when(DateTime t) => t.toLocal().toString().substring(0, 16);

  @override
  Widget build(BuildContext context) {
    final at = account.checkedAt;
    final (icon, color, label, detail) = switch (account.state) {
      NtripAccountState.verified => (
          Icons.verified_user,
          AppTheme.primaryGreen,
          'Authenticated',
          at == null ? null : 'Checked ${_when(at)}'
        ),
      NtripAccountState.rejected => (
          Icons.gpp_bad,
          AppTheme.errorColor,
          'Rejected by the caster',
          'Check again, or switch account and enter the password again.'
        ),
      _ => (
          Icons.gpp_maybe,
          AppTheme.warningText,
          'Not verified',
          'Saved on this phone. It is checked when corrections arrive.'
        ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(profile.user,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, fontSize: 16)),
                  Text(label,
                      style: TextStyle(
                          color: color, fontWeight: FontWeight.w600)),
                  Text('${profile.host}:${profile.port}',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: AppTheme.textSecondary)),
                  if (detail != null)
                    Text(detail,
                        style: TextStyle(
                            fontSize: 12, color: AppTheme.textSecondary)),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
                onPressed: busy ? null : onCheck,
                child: Text(busy ? 'Checking (up to 25 s)…' : 'Check again')),
            TextButton(
                onPressed: busy ? null : onSwitch,
                child: const Text('Switch account')),
            TextButton(
                onPressed: busy ? null : onSignOut,
                style: TextButton.styleFrom(foregroundColor: AppTheme.errorColor),
                child: const Text('Sign out')),
          ],
        ),
      ],
    );
  }
}
