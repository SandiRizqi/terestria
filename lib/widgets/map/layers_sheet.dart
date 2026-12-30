import 'package:flutter/material.dart';

import '../../models/layer_model.dart';
import '../../screens/layers/layers_screen.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../common/modal_parts.dart';

/// Panel Layers untuk semua peta: nyalakan atau matikan layer, dan tambah layer baru.
/// [reload] memuat ulang layer di peta setelah user kembali dari layar Layers.
Future<void> showLayersSheet(
  BuildContext context, {
  required List<LayerModel> layers,
  required Future<void> Function(LayerModel layer, bool active) onToggle,
  required Future<List<LayerModel>> Function() reload,
}) =>
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => LayersSheet(
        layers: layers,
        onToggle: onToggle,
        onAdd: () async {
          await Navigator.push(
              context, MaterialPageRoute(builder: (_) => const LayersScreen()));
          return reload();
        },
      ),
    );

class LayersSheet extends StatefulWidget {
  const LayersSheet(
      {super.key, required this.layers, required this.onToggle, required this.onAdd});

  final List<LayerModel> layers;
  final Future<void> Function(LayerModel layer, bool active) onToggle;

  /// Buka layar untuk menambah layer; hasilnya daftar layer terbaru.
  final Future<List<LayerModel>> Function() onAdd;

  @override
  State<LayersSheet> createState() => _LayersSheetState();
}

class _LayersSheetState extends State<LayersSheet> {
  late List<LayerModel> _layers = List.of(widget.layers);
  final _loading = <String>{};

  bool _failed = false;

  Future<void> _toggle(LayerModel layer, bool active) async {
    setState(() {
      _loading.add(layer.id);
      _failed = false;
    });
    var saved = false;
    try {
      await widget.onToggle(layer, active);
      saved = true;
    } catch (e, st) {
      logError('Could not change layer ${layer.id}', tag: 'LAYER', error: e, stack: st);
    }
    if (!mounted) return;
    setState(() {
      _loading.remove(layer.id);
      _failed = !saved;
      if (saved) {
        _layers = [
          for (final l in _layers) l.id == layer.id ? l.copyWith(isActive: active) : l,
        ];
      }
    });
  }

  Future<void> _add() async {
    final layers = await widget.onAdd();
    if (mounted) setState(() => _layers = List.of(layers));
  }

  @override
  Widget build(BuildContext context) => DraggableScrollableSheet(
        initialChildSize: 0.5,
        maxChildSize: 0.85,
        minChildSize: 0.25,
        builder: (_, scroll) => Material(
          color: AppTheme.cardBackground,
          borderRadius: sheetBorderRadius,
          clipBehavior: Clip.antiAlias,
          child: ListView(
            controller: scroll,
            padding: EdgeInsets.only(bottom: 16 + MediaQuery.viewPaddingOf(context).bottom),
            children: [
              SheetHeader(
                icon: Icons.layers_outlined,
                title: 'Layers',
                subtitle: '${_layers.where((l) => l.isActive).length} of ${_layers.length} active',
                trailing: TextButton(
                    onPressed: () => Navigator.pop(context), child: const Text('Done')),
              ),
              const Divider(height: 1),
              if (_layers.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                  child: Text('No layers on this phone yet. Add a file such as GeoJSON, KMZ, or SHP.',
                      style: TextStyle(fontSize: 14, color: AppTheme.textSecondary)),
                ),
              // Di dalam panel: snackbar tertutup oleh panel ini.
              if (_failed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Text('Could not change this layer. Try again.',
                      style: TextStyle(fontSize: 14, color: AppTheme.errorText)),
                ),
              for (final layer in _layers) MergeSemantics(child: _tile(layer)),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                child: OutlinedButton.icon(
                  onPressed: _add,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add layer'),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _tile(LayerModel layer) {
    final color = layer.style.fillColor;
    return ListTile(
      onTap: _loading.contains(layer.id) ? null : () => _toggle(layer, !layer.isActive),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.5), width: 2),
        ),
        child: Icon(layer.geometryIcon, color: color, size: 20),
      ),
      title: Text(layer.name,
          style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: layer.isActive ? AppTheme.textPrimary : AppTheme.textSecondary)),
      subtitle: Text(
          [layer.geometryType, if (layer.labelField != null) 'Label: ${layer.labelField}']
              .join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
      trailing: _loading.contains(layer.id)
          ? SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.primaryText))
          : Switch(
              value: layer.isActive,
              activeThumbColor: AppTheme.primaryGreen,
              onChanged: (v) => _toggle(layer, v)),
    );
  }
}
