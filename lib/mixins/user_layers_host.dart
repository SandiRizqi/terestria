import 'package:flutter/material.dart';

import '../models/layer_model.dart';
import '../services/layer_service.dart';
import '../utils/ui_feedback.dart';
import '../widgets/map/layers_sheet.dart';
import '../widgets/map/map_buttons.dart';
import '../widgets/map/user_layers.dart';

/// Layer milik user untuk layar peta: panggil [loadUserLayers] saat mulai, sisipkan
/// [userLayerWidgets] ke peta, dan taruh [buildLayersButton] di kolom tombol.
mixin UserLayersHost<T extends StatefulWidget> on State<T> {
  final _service = LayerService();
  List<LayerModel> _layers = const [];

  /// Digambar sekali saat layer berubah, bukan tiap peta bergeser.
  List<Widget> userLayerWidgets = const [];

  Future<List<LayerModel>> loadUserLayers() async {
    try {
      final layers = await _service.loadLayers();
      final json = {
        for (final l in layers)
          if (l.isActive) l: await _service.readGeoJson(l.filePath),
      };
      if (!mounted) return layers;
      final textScaler = MediaQuery.textScalerOf(context);
      setState(() {
        _layers = layers;
        userLayerWidgets = [
          for (final e in json.entries)
            if (e.value case final data?) ...buildUserLayer(e.key, data, textScaler: textScaler),
        ];
      });
    } catch (e, st) {
      if (mounted) {
        showErrorFeedback(context, 'Could not load the layers', error: e, stack: st, tag: 'LAYER');
      }
    }
    return _layers;
  }

  Widget buildLayersButton() => LayersMapButton(
        active: _layers.where((l) => l.isActive).length,
        onPressed: () => showLayersSheet(context, layers: _layers, reload: loadUserLayers,
            onToggle: (layer, active) async {
          await _service.toggleLayer(layer.id, active);
          await loadUserLayers();
        }),
      );
}
