// Token AppTheme akan menjadi getter yang ikut mode gelap (tasks/todo-locimap-port.md D2), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../models/form_field_model.dart';
import '../../services/compass/compass_state.dart';
import '../../theme/app_theme.dart';

/// Nilai yang dikunci: azimuth (K5) atau kemiringan (K6).
abstract class LockedValue {
  String get text;
  int get whole;
  double get oneDecimal;

  /// Diambil saat sensor belum layak (tanda peringatan).
  bool get warn;
}

/// Kemiringan yang dikunci (K6): `12.5° (22%)`.
class LockedTilt implements LockedValue {
  const LockedTilt(this.tiltText, this.angle);
  final String tiltText;
  final double angle;
  @override
  String get text => tiltText;
  @override
  int get whole => angle.round();
  @override
  double get oneDecimal => double.parse(angle.toStringAsFixed(1));
  @override
  bool get warn => false;
}

/// Azimuth yang dikunci (spec kompas, tasks/spec-locimap-port.md P1 K5).
class LockedReading implements LockedValue {
  const LockedReading({
    required this.azimuth,
    required this.reference,
    required this.at,
    this.accuracy,
    this.calibrated = true,
  });

  /// Dari [state]; null bila belum ada azimuth.
  static LockedReading? from(CompassState state, DateTime now) {
    final a = state.azimuth, ref = state.azimuthReference;
    if (a == null || ref == null) return null;
    return LockedReading(
      azimuth: a,
      reference: ref,
      at: now,
      accuracy: state.accuracy,
      calibrated: state.status == CompassStatus.ok,
    );
  }

  final double azimuth;
  final NorthReference reference;
  final DateTime at;
  final double? accuracy;
  final bool calibrated;

  int get degrees => azimuth.round() % 360;

  @override
  int get whole => degrees;
  @override
  double get oneDecimal => double.parse(azimuth.toStringAsFixed(1)) % 360;
  @override
  bool get warn => !calibrated;

  /// `65° true (±15°) 2026-11-19 22:56`, ditambah peringatan bila kompas belum layak.
  @override
  String get text => [
        '$degrees° ${reference == NorthReference.trueNorth ? 'true' : 'magnetic'}',
        if (accuracy != null) '(±${accuracy!.round()}°)',
        DateFormat('yyyy-MM-dd HH:mm').format(at),
        if (!calibrated) '(compass not calibrated)',
      ].join(' ');
}

/// Field form yang bisa diisi azimuth.
bool canHoldAzimuth(FormFieldModel f) =>
    f.type == FieldType.number || f.type == FieldType.decimal || f.type == FieldType.text;

/// Nilai untuk field: bilangan bulat, satu desimal, atau teks lengkap.
Object formValueFor(FieldType type, LockedValue r) => switch (type) {
      FieldType.number => r.whole,
      FieldType.decimal => r.oneDecimal,
      _ => r.text,
    };

/// Baris Lock / angka terkunci + Copy, Use in form, Unlock.
class AzimuthLockBar extends StatelessWidget {
  const AzimuthLockBar({
    super.key,
    required this.locked,
    required this.canLock,
    required this.onLock,
    required this.onUnlock,
    required this.onCopy,
    this.onUseInForm,
    this.lockLabel = 'Lock azimuth',
  });

  final LockedValue? locked;
  final String lockLabel;
  final bool canLock;
  final VoidCallback onLock, onUnlock, onCopy;

  /// Null di layar menu (tanpa project, spec K5).
  final VoidCallback? onUseInForm;

  @override
  Widget build(BuildContext context) {
    final l = locked;
    if (l == null) {
      return Center(
        child: FilledButton.icon(
          onPressed: canLock ? onLock : null,
          icon: const Icon(Icons.lock_outline_rounded),
          label: Text(lockLabel),
          style: FilledButton.styleFrom(minimumSize: const Size(48, 44)),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppTheme.primarySoft, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.lock_rounded, color: AppTheme.primaryGreen, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(l.text,
                style: TextStyle(fontWeight: FontWeight.w700, color: AppTheme.textPrimary, fontSize: 15)),
          ),
          if (l.warn) Icon(Icons.warning_amber_rounded, color: AppTheme.warningColor, size: 20),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          OutlinedButton.icon(onPressed: onCopy, icon: const Icon(Icons.copy_rounded, size: 18), label: const Text('Copy')),
          if (onUseInForm != null)
            OutlinedButton.icon(
                onPressed: onUseInForm,
                icon: const Icon(Icons.edit_note_rounded, size: 18),
                label: const Text('Use in form')),
          TextButton(onPressed: onUnlock, child: const Text('Unlock')),
        ]),
      ]),
    );
  }
}

/// Pilih field form untuk azimuth; [last] terpilih lebih dulu (diingat per project).
Future<FormFieldModel?> showAzimuthFieldPicker(BuildContext context,
        {required List<FormFieldModel> fields, String? last}) =>
    showModalBottomSheet<FormFieldModel>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(title: Text('Put the value in', style: TextStyle(fontWeight: FontWeight.w700))),
          for (final f in fields)
            ListTile(
              leading: Icon(f.label == last ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(f.label),
              subtitle: Text(switch (f.type) {
                FieldType.number => 'Whole number',
                FieldType.decimal => 'One decimal',
                _ => 'Full text',
              }),
              onTap: () => Navigator.pop(context, f),
            ),
          if (fields.isEmpty)
            const ListTile(title: Text('This form has no number, decimal, or text field.')),
        ]),
      ),
    );
