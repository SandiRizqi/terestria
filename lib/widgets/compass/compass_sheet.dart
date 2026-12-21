// Token AppTheme adalah getter yang ikut mode gelap (tasks/spec-locimap-port.md P3), jadi
// widget di sini sengaja tidak const.
// ignore_for_file: prefer_const_constructors

import 'package:flutter/material.dart';

import '../../services/compass/compass_controller.dart';
import '../../theme/app_theme.dart';
import 'compass_panel.dart';
import '../common/modal_parts.dart';

/// Kompas sebagai sheet di atas peta (spec kompas, tasks/spec-locimap-port.md P1 K3), isi sama dengan layar menu. Sensor
/// hanya hidup selama sheet terbuka.
Future<void> showCompassSheet(BuildContext context,
        {CompassController? controller, VoidCallback? onPickRecord, CompassFormTarget? form}) =>
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      showDragHandle: false, // handle sendiri, bukan dari tema
      barrierColor: Colors.black26,
      builder: (_) => CompassSheet(controller: controller, onPickRecord: onPickRecord, form: form),
    );

class CompassSheet extends StatefulWidget {
  const CompassSheet({super.key, this.controller, this.onPickRecord, this.form});

  /// Lihat [CompassPanel.form].
  final CompassFormTarget? form;

  /// Lihat [CompassPanel.onPickRecord].
  final VoidCallback? onPickRecord;

  /// Untuk test; default controller dengan sensor asli, dibuang saat sheet ditutup.
  final CompassController? controller;

  @override
  State<CompassSheet> createState() => _CompassSheetState();
}

class _CompassSheetState extends State<CompassSheet> {
  late final CompassController _controller = widget.controller ?? CompassController();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        initialChildSize: 0.62,
        minChildSize: 0.35,
        maxChildSize: 0.95,
        expand: false,
        builder: (context, scroll) => DecoratedBox(
          decoration: BoxDecoration(
            color: AppTheme.scaffoldBackground,
            borderRadius: sheetBorderRadius,
          ),
          child: CompassPanel(
            controller: _controller,
            scrollController: scroll,
            onPickRecord: widget.onPickRecord,
            form: widget.form,
            header: const SheetHandle(),
          ),
        ),
      );
}
