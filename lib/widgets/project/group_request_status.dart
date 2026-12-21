import 'package:flutter/material.dart';

import '../../models/group_request.dart';
import '../../services/group_requests/group_compat.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Tampilan status permintaan project group. Warna hanya dari [AppTheme], dan status selalu
/// tertulis, tidak hanya berupa warna.

bool _alreadyInGroup(GroupRequest r) => r.errorCode == 'already_in_group';

String groupRequestLabel(GroupRequest r) => switch (r.state) {
      GroupRequestState.waitingToSend => 'Waiting to send',
      GroupRequestState.notSent => _alreadyInGroup(r) ? 'Already in group' : 'Not sent',
      GroupRequestState.cancelling => 'Cancelling',
      GroupRequestState.waitingForApproval => 'Waiting for approval',
      GroupRequestState.approved => 'Approved',
      GroupRequestState.removedFromGroup => 'Removed from group',
      GroupRequestState.rejected => 'Rejected',
      GroupRequestState.cancelled => 'Cancelled',
    };

Color groupRequestColor(GroupRequest r) => switch (r.state) {
      GroupRequestState.approved => AppTheme.successColor,
      GroupRequestState.rejected => AppTheme.errorColor,
      GroupRequestState.notSent =>
        _alreadyInGroup(r) ? AppTheme.successColor : AppTheme.errorColor,
      GroupRequestState.removedFromGroup => AppTheme.warningColor,
      _ => AppTheme.primaryBlue,
    };

String? _explanation(GroupRequest r) => switch (r.state) {
      GroupRequestState.waitingToSend =>
        'It is sent when this phone is online and the project is synced.',
      GroupRequestState.cancelling => 'It is cancelled when this phone is online.',
      GroupRequestState.waitingForApproval => 'An admin will approve or reject it.',
      GroupRequestState.approved => 'This project is in the group.',
      GroupRequestState.removedFromGroup => 'An admin took this project out of the group.',
      GroupRequestState.notSent => r.errorMessage,
      _ => null,
    };

/// Yang perlu dilihat user lebih dulu: ditolak atau tidak terkirim, menunggu, lalu selesai.
int groupRequestPriority(GroupRequest r) => switch (r.state) {
      GroupRequestState.rejected || GroupRequestState.removedFromGroup => 0,
      GroupRequestState.notSent => _alreadyInGroup(r) ? 2 : 0,
      GroupRequestState.approved => 2,
      _ => 1,
    };

/// Satu baris di header detail project; ketuk untuk membuka layar Project groups.
class GroupRequestSummaryRow extends StatelessWidget {
  final List<GroupRequest> requests;
  final VoidCallback onTap;

  const GroupRequestSummaryRow({super.key, required this.requests, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final first = ([...requests]
          ..sort((a, b) => groupRequestPriority(a).compareTo(groupRequestPriority(b))))
        .first;
    final more = requests.length - 1;
    final radius = BorderRadius.circular(16);
    return Material(
      color: AppTheme.cardBackground,
      shape: RoundedRectangleBorder(
          borderRadius: radius, side: BorderSide(color: AppTheme.borderColor)),
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Icon(Icons.folder_shared_outlined, size: 20, color: AppTheme.textSecondary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    more == 0 ? first.groupName : '${first.groupName} and $more more',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child:
                        StatusPill(label: groupRequestLabel(first), color: groupRequestColor(first)),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: AppTheme.textSecondary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kartu satu permintaan dengan penjelasan lengkap dan tindakannya.
class GroupRequestCard extends StatelessWidget {
  final GroupRequest request;
  final VoidCallback onCancel;

  /// Null: group sudah tidak menerima permintaan.
  final VoidCallback? onSendAgain;

  const GroupRequestCard(
      {super.key, required this.request, required this.onCancel, required this.onSendAgain});

  @override
  Widget build(BuildContext context) {
    final explanation = _explanation(request);
    final canSendAgain = !request.isActive;
    return TemplateCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(request.groupName,
              style: TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
          const SizedBox(height: 6),
          StatusPill(label: groupRequestLabel(request), color: groupRequestColor(request)),
          if (explanation != null && explanation.isNotEmpty) ...[
            const SizedBox(height: 8),
            _text(explanation),
          ],
          if (request.errorIssues.isNotEmpty) ...[
            const SizedBox(height: 8),
            CompatIssueList(request.errorIssues, isError: true),
          ],
          if (request.local == null && request.decisionNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            _text(request.state == GroupRequestState.rejected
                ? 'Reason: ${request.decisionNote}'
                : 'Note from the admin: ${request.decisionNote}'),
          ],
          if (canSendAgain && onSendAgain == null) ...[
            const SizedBox(height: 8),
            _text('This group does not accept requests now.'),
          ],
          if (request.canCancel || (canSendAgain && onSendAgain != null)) ...[
            const SizedBox(height: 10),
            request.canCancel
                ? OutlinedButton(onPressed: onCancel, child: const Text('Cancel request'))
                : FilledButton(onPressed: onSendAgain, child: const Text('Send again')),
          ],
        ],
      ),
    );
  }

  Widget _text(String text) =>
      Text(text, style: TextStyle(fontSize: 13.5, height: 1.4, color: AppTheme.textPrimary));
}

/// Daftar masalah kecocokan: yang harus diperbaiki ([isError]) atau sekadar catatan.
class CompatIssueList extends StatelessWidget {
  final List<CompatIssue> issues;
  final bool isError;

  const CompatIssueList(this.issues, {super.key, required this.isError});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final issue in issues)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(isError ? Icons.build_circle_outlined : Icons.info_outline_rounded,
                      size: 20, color: isError ? AppTheme.errorText : AppTheme.infoText),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(issue.message,
                        style:
                            TextStyle(fontSize: 14, height: 1.4, color: AppTheme.textPrimary)),
                  ),
                ],
              ),
            ),
        ],
      );
}
