import 'package:flutter/material.dart';

import '../../models/project_model.dart';
import '../../theme/app_theme.dart';
import '../common/modal_parts.dart';

/// Akses ke project dicabut (tasks/spec-sync-access-lost.md): banner, dialog sekali per
/// kejadian, dan konfirmasi hapus dari HP. Warna hanya dari [AppTheme].

String accessLostTitle(Project project) => switch (project.accessLost) {
      'deleted' => 'This project was deleted on the server',
      Project.sendOnlyAccess => 'You were removed from this assignment',
      _ => 'You no longer have access to this project',
    };

/// Pilihan user di [showAccessLostDialog].
enum AccessLostChoice { export, remove, keep }

class AccessLostBanner extends StatelessWidget {
  final Project project;
  final bool hasUnsent;
  final VoidCallback onExport;
  final VoidCallback onRemove;

  const AccessLostBanner({
    super.key,
    required this.project,
    required this.hasUnsent,
    required this.onExport,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.warningSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.lock_outline_rounded, color: AppTheme.warningText, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(accessLostTitle(project),
                  style: TextStyle(
                      fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            ),
          ]),
          const SizedBox(height: 4),
          Text(
            hasUnsent
                ? project.canSend
                    ? 'You cannot record new points. Points not sent yet will still be sent.'
                    : 'View only. Points not sent yet can no longer be uploaded; export them to keep a copy.'
                : 'View only. You can still look at and export the points on this phone.',
            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              // Titik yang masih akan dikirim jangan sampai ikut terhapus.
              if (!(hasUnsent && project.canSend))
                OutlinedButton(
                  onPressed: onRemove,
                  style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorText),
                  child: const Text('Remove from this phone'),
                ),
              FilledButton(
                onPressed: onExport,
                child: Text(hasUnsent ? 'Export unsent data' : 'Export data'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Dialog saat akses baru saja hilang. null = ditutup tanpa memilih (sama dengan keep).
Future<AccessLostChoice?> showAccessLostDialog(BuildContext context, Project project,
    {required bool hasUnsent}) {
  return showDialog<AccessLostChoice>(
    context: context,
    builder: (context) => AppAlertDialog(
      title: Text(accessLostTitle(project)),
      content: Text(hasUnsent
          ? '"${project.name}" has points that were not sent yet. Export them first so they are not lost, '
              'then remove the project from this phone or keep it view-only.'
          : 'Remove "${project.name}" from this phone, or keep it view-only?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, AccessLostChoice.keep),
          child: const Text('Keep view-only'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, AccessLostChoice.remove),
          style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
          child: const Text('Remove from this phone'),
        ),
        if (hasUnsent)
          FilledButton(
            onPressed: () => Navigator.pop(context, AccessLostChoice.export),
            child: const Text('Export unsent data'),
          ),
      ],
    ),
  );
}

/// Konfirmasi hapus project dari HP. true = hapus.
Future<bool> confirmRemoveProject(BuildContext context, {required bool hasUnsent}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AppAlertDialog(
      title: const Text('Remove from this phone?'),
      content: Text(
          '${hasUnsent ? 'Points not sent yet will be lost unless you exported them. ' : ''}'
          'This removes the project, its points and photos from this phone. It cannot be undone.'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
          child: const Text('Remove'),
        ),
      ],
    ),
  );
  return ok == true;
}
