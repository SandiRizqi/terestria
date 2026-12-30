import 'package:flutter/material.dart';

import '../../../models/assignment.dart';
import '../../../services/assignments/assignment_rules.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/modal_parts.dart';
import '../../../widgets/tracking/active_tracking_panel.dart' show formatDistance;
import 'assignment_parts.dart';

enum TargetAction { navigate, record, openRecord }

/// Info satu target beserta tindakannya. [block] = alasan Record mati.
Future<TargetAction?> showTargetSheet(BuildContext context,
        {required AssignmentTarget target,
        required String? username,
        required double? distance,
        required bool locationOff,
        required String? block,
        required bool hasRecord}) =>
    showModalBottomSheet<TargetAction>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TargetSheet(
          target: target,
          username: username,
          distance: distance,
          locationOff: locationOff,
          block: block,
          hasRecord: hasRecord),
    );

/// `last_condition` → `Last condition`. Isi `info` ditentukan jenis tugasnya di server.
String infoLabel(String key) {
  final words = key.replaceAll(RegExp('[_-]+'), ' ').trim();
  return words.isEmpty ? key : words[0].toUpperCase() + words.substring(1);
}

class _TargetSheet extends StatelessWidget {
  const _TargetSheet(
      {required this.target,
      required this.username,
      required this.distance,
      required this.locationOff,
      required this.block,
      required this.hasRecord});

  final AssignmentTarget target;
  final String? username;
  final double? distance;
  final bool locationOff;
  final String? block;
  final bool hasRecord;

  @override
  Widget build(BuildContext context) {
    final t = target;
    final rows = {
      if (t.doneBy != null && t.status != TargetStatus.todo)
        'Recorded by': sameUser(t.doneBy, username) ? 'You' : t.doneBy!,
      if (t.assigneeName != null)
        'Assigned to': sameUser(t.assigneeName, username) ? 'You' : t.assigneeName!,
      for (final e in t.info.entries)
        if (e.value != null && e.value is! Map && e.value is! List && '${e.value}'.trim().isNotEmpty)
          infoLabel(e.key): '${e.value}',
    };
    void done(TargetAction action) => Navigator.pop(context, action);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(modalPadding, 0, modalPadding, modalPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetHeader(
                padding: EdgeInsets.zero,
                title: t.code,
                subtitle: t.label.isEmpty || t.label == t.code ? null : t.label),
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                TargetStatusLabel(t),
                Text(
                    !t.hasPosition
                        ? 'No location for this target'
                        : distance == null
                            ? locationOff
                                ? 'Location is off. Allow it in the phone settings.'
                                : 'Waiting for GPS'
                            : '${formatDistance(distance!)} away',
                    style: TextStyle(fontSize: 13, color: AppTheme.textSecondary)),
              ],
            ),
            const SizedBox(height: 10),
            for (final e in rows.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: '${e.key}: ', style: TextStyle(color: AppTheme.textSecondary)),
                  TextSpan(
                      text: e.value,
                      style: TextStyle(
                          color: AppTheme.textPrimary, fontWeight: FontWeight.w600)),
                ])),
              ),
            if (block != null)
              Container(
                margin: const EdgeInsets.only(top: 4),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                    color: AppTheme.warningSoft, borderRadius: BorderRadius.circular(10)),
                child: Text(block!, style: TextStyle(color: AppTheme.textPrimary)),
              ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: block == null ? () => done(TargetAction.record) : null,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 50)),
              icon: const Icon(Icons.add_location_alt_rounded, size: 20),
              label: const Text('Record'),
            ),
            if (t.hasPosition) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => done(TargetAction.navigate),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
                icon: const Icon(Icons.navigation_rounded, size: 20),
                label: const Text('Navigate'),
              ),
            ],
            if (hasRecord)
              TextButton(
                onPressed: () => done(TargetAction.openRecord),
                style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                child: const Text('Open my record'),
              ),
          ],
        ),
      ),
    );
  }
}
