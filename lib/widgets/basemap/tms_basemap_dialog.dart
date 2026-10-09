import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../../models/basemap_model.dart';
import '../../theme/app_theme.dart';
import '../common/template_parts.dart';

/// Isian basemap TMS (template "Add Basemap"): nama, URL template,
/// atribusi, rentang zoom 0–20, dan petunjuk format. Dipakai layar tambah
/// basemap (sumber TMS URL) dan [TmsBasemapDialog] (edit).
///
/// [TmsBasemapFormState.submit] memvalidasi lalu mengembalikan [Basemap]
/// (null bila tidak valid). Aturan validasi sama dengan dialog lama.
class TmsBasemapForm extends StatefulWidget {
  final Basemap? initial;

  const TmsBasemapForm({super.key, this.initial});

  @override
  State<TmsBasemapForm> createState() => TmsBasemapFormState();
}

class TmsBasemapFormState extends State<TmsBasemapForm> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _urlController = TextEditingController();
  final _attributionController = TextEditingController();
  final _uuid = const Uuid();

  int _minZoom = 0;
  int _maxZoom = 18;

  @override
  void initState() {
    super.initState();
    final basemap = widget.initial;
    if (basemap != null) {
      _nameController.text = basemap.name;
      _urlController.text = basemap.urlTemplate;
      _attributionController.text = basemap.attribution ?? '';
      _minZoom = basemap.minZoom;
      _maxZoom = basemap.maxZoom;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    _attributionController.dispose();
    super.dispose();
  }

  /// Basemap dari isian, atau null bila belum valid.
  Basemap? submit() {
    if (!_formKey.currentState!.validate()) return null;
    return Basemap(
      id: widget.initial?.id ?? _uuid.v4(),
      name: _nameController.text.trim(),
      type: BasemapType.custom,
      urlTemplate: _urlController.text.trim(),
      minZoom: _minZoom,
      maxZoom: _maxZoom,
      attribution: _attributionController.text.trim().isEmpty
          ? null
          : _attributionController.text.trim(),
    );
  }

  InputDecoration _decoration(String hint) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: Colors.grey.shade300),
    );
    return InputDecoration(
      hintText: hint,
      filled: true,
      fillColor: AppTheme.cardBackground,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: AppTheme.primaryGreen, width: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FormSectionLabel('Basemap Name'),
          TextFormField(
            key: const ValueKey('basemap-field-name'),
            controller: _nameController,
            textInputAction: TextInputAction.next,
            decoration: _decoration('e.g., My Custom Map'),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Please enter a name';
              }
              return null;
            },
          ),
          const SizedBox(height: 18),
          const FormSectionLabel('TMS URL Template'),
          TextFormField(
            key: const ValueKey('basemap-field-url'),
            controller: _urlController,
            maxLines: 2,
            minLines: 1,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 14.5),
            decoration: _decoration('https://example.com/{z}/{x}/{y}.png'),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return 'Please enter URL template';
              }
              if (!value.contains('{z}') ||
                  !value.contains('{x}') ||
                  !value.contains('{y}')) {
                return 'URL must contain {z}, {x}, and {y}';
              }
              return null;
            },
          ),
          const SizedBox(height: 18),
          const FormSectionLabel('Attribution (optional)'),
          TextFormField(
            key: const ValueKey('basemap-field-attribution'),
            controller: _attributionController,
            decoration: _decoration('© Map Provider'),
          ),
          const SizedBox(height: 18),
          FormSectionLabel(
            'Zoom range',
            trailing: Text(
              'Min $_minZoom · Max $_maxZoom',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.textPrimary,
              ),
            ),
          ),
          RangeSlider(
            values: RangeValues(_minZoom.toDouble(), _maxZoom.toDouble()),
            min: 0,
            max: 20,
            divisions: 20,
            activeColor: AppTheme.primaryGreen,
            labels: RangeLabels('$_minZoom', '$_maxZoom'),
            onChanged: (values) => setState(() {
              _minZoom = values.start.round();
              _maxZoom = values.end.round();
            }),
          ),
          const SizedBox(height: 8),
          _buildInfoBox(),
        ],
      ),
    );
  }

  Widget _buildInfoBox() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppTheme.primaryGreen.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: AppTheme.primaryGreen),
              SizedBox(width: 8),
              Text(
                'TMS URL Format',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.primaryGreen,
                ),
              ),
            ],
          ),
          SizedBox(height: 8),
          Text(
            'Use {z} for zoom, {x} for X coordinate, {y} for Y coordinate.\n'
            'Example: https://tile.server.com/{z}/{x}/{y}.png\n\n'
            'Tiles will be cached automatically for offline use.',
            style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// Tombol utama penuh lebar di bawah layar (template "Save").
class BasemapPrimaryBar extends StatelessWidget {
  final String label;
  final VoidCallback onPressed;

  const BasemapPrimaryBar(
      {super.key, required this.label, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
          ),
          child: Text(label,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ),
    );
  }
}

/// Layar penuh tambah/edit basemap TMS. Nilai kembali: [Basemap] (Save) atau
/// null (tutup) — sama dengan dialog lama.
class TmsBasemapDialog extends StatefulWidget {
  final Basemap? basemap;

  const TmsBasemapDialog({super.key, this.basemap});

  @override
  State<TmsBasemapDialog> createState() => _TmsBasemapDialogState();
}

class _TmsBasemapDialogState extends State<TmsBasemapDialog> {
  final _form = GlobalKey<TmsBasemapFormState>();

  void _save() {
    final basemap = _form.currentState!.submit();
    if (basemap != null) Navigator.pop(context, basemap);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppTheme.scaffoldBackground,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(
          context,
          title: widget.basemap == null ? 'Add TMS Basemap' : 'Edit Basemap',
          close: true,
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [TmsBasemapForm(key: _form, initial: widget.basemap)],
        ),
        bottomNavigationBar: BasemapPrimaryBar(label: 'Save', onPressed: _save),
      ),
    );
  }
}
