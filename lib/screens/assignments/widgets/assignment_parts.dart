import 'package:flutter/material.dart';

import '../../../models/assignment.dart';
import '../../../services/assignments/assignment_rules.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/template_parts.dart';

/// Tampilan status target. Ikonnya berbeda untuk setiap status, jadi tidak bergantung pada warna.
({String label, IconData icon, Color color}) targetLook(AssignmentTarget t) => t.cancelled
    ? (label: 'Removed', icon: Icons.block_rounded, color: _grey)
    : statusLook(t.status);

const _grey = LightPalette.textSecondary; // latar ikon putih, sama di mode gelap

({String label, IconData icon, Color color}) statusLook(TargetStatus s) => switch (s) {
      TargetStatus.todo => (
          label: 'To do',
          icon: Icons.flag_rounded,
          color: AppTheme.infoFill
        ),
      TargetStatus.sending => (
          label: 'Waiting to send',
          icon: Icons.cloud_upload_rounded,
          color: _grey
        ),
      TargetStatus.submitted => (
          label: 'Waiting for review',
          icon: Icons.hourglass_top_rounded,
          color: AppTheme.warningFill
        ),
      TargetStatus.rejected => (
          label: 'Rejected',
          icon: Icons.close_rounded,
          color: AppTheme.errorFill
        ),
      TargetStatus.approved => (
          label: 'Approved',
          icon: Icons.check_rounded,
          color: AppTheme.primaryGreen
        ),
      TargetStatus.reportedElsewhere => (
          label: 'Reported on web',
          icon: Icons.language_rounded,
          color: AppTheme.darkGreen
        ),
    };

/// Bulatan berikon untuk target di peta dan di daftar.
class TargetDot extends StatelessWidget {
  const TargetDot(this.target, {super.key, this.size = 30, this.selected = false});

  final AssignmentTarget target;
  final double size;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final look = targetLook(target);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: look.color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: selected ? 4 : 2),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 3)],
      ),
      child: Icon(look.icon, size: size * 0.55, color: Colors.white),
    );
  }
}

class TargetStatusLabel extends StatelessWidget {
  const TargetStatusLabel(this.target, {super.key});

  final AssignmentTarget target;

  @override
  Widget build(BuildContext context) {
    final look = targetLook(target);
    final color = AppTheme.readable(look.color);
    return Text.rich(
      TextSpan(children: [
        WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(look.icon, size: 16, color: color))),
        TextSpan(text: look.label),
      ]),
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color),
    );
  }
}

/// Lencana keadaan tugas; tugas yang bisa dikerjakan tanpa catatan tidak berlencana.
class AssignmentPill extends StatelessWidget {
  const AssignmentPill(this.assignment, {super.key, required this.now});

  final Assignment assignment;
  final DateTime now;

  @override
  Widget build(BuildContext context) => switch (currentStatus(assignment, now)) {
        AssignmentStatus.completed => StatusPill(label: 'Closed', color: AppTheme.textSecondary),
        AssignmentStatus.cancelled => StatusPill(label: 'Cancelled', color: AppTheme.textSecondary),
        AssignmentStatus.paused => const StatusPill(label: 'Paused', color: AppTheme.warningColor),
        AssignmentStatus.active => isOverdue(assignment, now)
            ? const StatusPill(label: 'Overdue', color: AppTheme.errorColor)
            : assignmentBlock(assignment, now) != null
                ? StatusPill(label: 'Not started', color: AppTheme.textSecondary)
                : const SizedBox.shrink(),
      };
}

/// Bilah progres dan teks "12 of 48 done".
class AssignmentProgress extends StatelessWidget {
  const AssignmentProgress(this.progress, {super.key, this.dueOn});

  final ({int done, int total}) progress;
  final String? dueOn;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(fontSize: 13, color: AppTheme.textSecondary);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: progress.total == 0 ? 0 : progress.done / progress.total,
            minHeight: 6,
            color: AppTheme.primaryText,
            backgroundColor: AppTheme.borderColor,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(
                progress.total == 0
                    ? 'No targets yet'
                    : '${progress.done} of ${progress.total} done',
                style: style.copyWith(fontWeight: FontWeight.w600, color: AppTheme.textPrimary)),
            if (dueOn != null) Text('Due ${formatDay(dueOn!)}', style: style),
          ],
        ),
      ],
    );
  }
}

/// Baris chip pilihan tunggal, gaya sama dengan saringan daftar Projects.
class AssignmentChips<T> extends StatelessWidget {
  const AssignmentChips(
      {super.key, required this.options, required this.selected, required this.onSelected});

  final Map<T, String> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (final MapEntry(key: value, value: label) in options.entries)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: selected == value,
                  showCheckmark: false,
                  onSelected: (_) => onSelected(value),
                  selectedColor: AppTheme.inkFill,
                  backgroundColor: AppTheme.cardBackground,
                  side: BorderSide(
                      color: selected == value ? AppTheme.inkFill : AppTheme.borderColor),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  labelStyle: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: selected == value ? Colors.white : AppTheme.textPrimary,
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Pesan di tengah layar kosong. Di dalam daftar supaya tarik-untuk-menyegarkan tetap jalan.
class AssignmentEmpty extends StatelessWidget {
  const AssignmentEmpty({super.key, required this.title, this.text});

  final String title;
  final String? text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 56),
        child: Column(
          children: [
            Icon(Icons.assignment_outlined, size: 44, color: AppTheme.textSecondary),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 17, fontWeight: FontWeight.w700, color: AppTheme.textPrimary)),
            if (text != null) ...[
              const SizedBox(height: 4),
              Text(text!,
                  textAlign: TextAlign.center, style: TextStyle(color: AppTheme.textSecondary)),
            ],
          ],
        ),
      );
}
