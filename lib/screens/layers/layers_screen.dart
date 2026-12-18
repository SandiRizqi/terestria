
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/layer_model.dart';
import '../../services/layer_import/layer_importer.dart';
import '../../services/layer_import/zipped_shapefile.dart';
import '../../services/layer_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/layers/shapefile_picker_dialog.dart';
import '../../widgets/style/style_editor.dart';

class LayersScreen extends StatefulWidget {
  const LayersScreen({Key? key}) : super(key: key);

  @override
  State<LayersScreen> createState() => _LayersScreenState();
}

class _LayersScreenState extends State<LayersScreen> {
  final LayerService _service = LayerService();
  final _uuid = const Uuid();

  List<LayerModel> _layers = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final layers = await _service.loadLayers();
    if (mounted) {
      setState(() {
        _layers = layers;
        _isLoading = false;
      });
    }
  }

  // ────────────────────────────────────────────
  // Import layer (GeoJSON / SHP zip / GPX / KML)
  // ────────────────────────────────────────────

  Future<void> _importLayer() async {
    // FileType.any: Android tak mengenali MIME .geojson/.kml/.gpx; format
    // divalidasi LayerImporter (ekstensi + isi).
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
    );
    if (result == null || result.files.single.path == null) return;

    final sourcePath = result.files.single.path!;
    final fileName = result.files.single.name;

    // Zip berisi beberapa shapefile → user memilih, lalu impor ulang.
    String? shapefileName;
    LayerImportResult? imported;
    while (imported == null) {
      try {
        imported = await _runWithProgress(() => importLayerFile(sourcePath,
            fileName: fileName, shapefileName: shapefileName));
      } on MultipleShapefilesException catch (e) {
        if (!mounted) return;
        shapefileName = await showShapefilePicker(context, e.names);
        if (shapefileName == null) return;
      } on LayerImportException catch (e) {
        logWarn('Impor layer "$fileName" ditolak: ${e.message}', tag: 'LAYER');
        _showError(e.message);
        return;
      } catch (e, st) {
        logError('Impor layer "$fileName" gagal',
            tag: 'LAYER', error: e, stack: st);
        _showError('Could not read the file. ${friendlyErrorMessage(e)}');
        return;
      }
    }
    logInfo(
        'Impor layer "$fileName"${shapefileName == null ? '' : ' [$shapefileName]'} '
        '(${imported.format.name}): '
        '${imported.featureCount} fitur ${imported.geometryType}',
        tag: 'LAYER');

    final geometryType = imported.geometryType;
    final layerId = _uuid.v4();
    final newLayer = LayerModel(
      id: layerId,
      name: shapefileName?.split('/').last ?? imported.defaultName,
      filePath: sourcePath, // temp; replaced after import
      geometryType: geometryType,
      style: _defaultStyleForType(geometryType),
      isActive: true,
      createdAt: DateTime.now(),
    );

    if (!mounted) return;
    final edited = await _showStyleEditor(
        layer: newLayer, propKeys: imported.propertyKeys, isNew: true);
    if (edited == null) return;

    try {
      final storedPath =
          await _service.saveGeoJsonText(imported.geoJsonText, edited.id);
      final saved = edited.copyWith(filePath: storedPath);
      await _service.saveLayer(saved);
      _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Row(children: [
            const Icon(Icons.check_circle, color: Colors.white),
            const SizedBox(width: 8),
            Text('Layer "${saved.name}" added'),
          ]),
          backgroundColor: AppTheme.successFill,
        ));
      }
    } catch (e) {
      _showError(loggedErrorMessage('Could not save the layer', e, tag: 'LAYER'));
    }
  }

  /// Tampilkan dialog "Memproses berkas…" selama [task] berjalan.
  Future<T> _runWithProgress<T>(Future<T> Function() task) async {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(children: [
            SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Expanded(child: Text('Processing the file…')),
          ]),
        ),
      ),
    );
    try {
      return await task();
    } finally {
      if (mounted) Navigator.of(context, rootNavigator: true).pop();
    }
  }

  // ────────────────────────────────────────────
  // Edit / Delete / Toggle
  // ────────────────────────────────────────────

  Future<void> _editLayer(LayerModel layer) async {
    final geoJson = await _service.readGeoJson(layer.filePath);
    final propKeys = geoJson != null
        ? LayerService.detectPropertyKeys(geoJson)
        : <String>[];

    if (!mounted) return;
    final edited = await _showStyleEditor(
        layer: layer, propKeys: propKeys, isNew: false);
    if (edited == null) return;
    await _service.saveLayer(edited);
    _load();
  }

  Future<void> _deleteLayer(LayerModel layer) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Layer'),
        content: Text('Delete "${layer.name}"? This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _service.deleteLayer(layer.id);
    _load();
  }

  Future<void> _toggleLayer(LayerModel layer, bool value) async {
    await _service.toggleLayer(layer.id, value);
    _load();
  }

  Future<LayerModel?> _showStyleEditor({
    required LayerModel layer,
    required List<String> propKeys,
    required bool isNew,
  }) =>
      showModalBottomSheet<LayerModel>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _StyleEditorSheet(
            layer: layer, propKeys: propKeys, isNew: isNew),
      );

  // ────────────────────────────────────────────
  // Helpers
  // ────────────────────────────────────────────

  LayerStyle _defaultStyleForType(String type) {
    switch (type) {
      case 'Point':
        return LayerStyle(
            fillColor: Colors.red.shade400,
            fillOpacity: 0.9,
            strokeColor: Colors.red.shade700,
            strokeWidth: 2,
            pointSize: 8);
      case 'LineString':
        return LayerStyle(
            fillColor: Colors.blue.shade400,
            fillOpacity: 0.9,
            strokeColor: Colors.blue.shade600,
            strokeWidth: 3,
            pointSize: 6);
      default:
        return LayerStyle(
            fillColor: Colors.green.shade400,
            fillOpacity: 0.3,
            strokeColor: Colors.green.shade700,
            strokeWidth: 2,
            pointSize: 6);
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [
        const Icon(Icons.error, color: Colors.white),
        const SizedBox(width: 8),
        Expanded(child: Text(msg)),
      ]),
      backgroundColor: AppTheme.errorFill,
    ));
  }

  // ────────────────────────────────────────────
  // Build
  // ────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(
        context,
        title: 'Layers',
        actions: [
          TileIconButton(
            icon: Icons.refresh_rounded,
            tooltip: 'Refresh',
            onPressed: _load,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: ContentWidth(child: SafeArea(
        bottom: false,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : _layers.isEmpty
                ? _buildEmptyState()
                : ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                        16, 4, 16, 96 + MediaQuery.paddingOf(context).bottom),
                    itemCount: _layers.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) => _buildLayerCard(_layers[i]),
                  ),
      )),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _importLayer,
        backgroundColor: AppTheme.primaryColor,
        foregroundColor: Colors.white,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Import', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  Widget _buildEmptyState() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const IconTile(
                  icon: Icons.layers_outlined,
                  color: AppTheme.primaryGreen,
                  size: 80),
              const SizedBox(height: 18),
              Text('No Layers Yet',
                  style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary)),
              const SizedBox(height: 8),
              Text(
                  'Import a GeoJSON, zipped Shapefile, GPX, or KML file\n'
                  'to add a layer',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(color: AppTheme.textSecondary, fontSize: 15)),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _importLayer,
                icon: const Icon(Icons.upload_file_rounded),
                label: const Text('Import Layer',
                    style: TextStyle(fontWeight: FontWeight.bold)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryColor,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _buildLayerCard(LayerModel layer) {
    // Warna ubin = warna gaya layer itu sendiri (bukan palet app).
    final color = layer.style.fillColor;
    return TemplateCard(
      padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      child: Row(
        children: [
          IconTile(icon: layer.geometryIcon, color: color, size: 48),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(layer.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                        color: AppTheme.textPrimary)),
                const SizedBox(height: 4),
                Row(children: [
                  _TypeBadge(type: layer.geometryType, color: color),
                  if (layer.labelField != null) ...[
                    const SizedBox(width: 6),
                    Icon(Icons.label_outline,
                        size: 13, color: AppTheme.textSecondary),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(layer.labelField!,
                          style: TextStyle(
                              fontSize: 12, color: AppTheme.textSecondary),
                          overflow: TextOverflow.ellipsis),
                    ),
                  ],
                ]),
              ],
            ),
          ),
          // Toggle active
          Switch(
            value: layer.isActive,
            activeTrackColor: AppTheme.primaryGreen,
            onChanged: (v) => _toggleLayer(layer, v),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          // Context menu
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (val) {
              if (val == 'edit') _editLayer(layer);
              if (val == 'delete') _deleteLayer(layer);
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                  value: 'edit',
                  child: Row(children: [
                    Icon(Icons.edit_outlined, size: 18),
                    SizedBox(width: 8),
                    Text('Edit Style'),
                  ])),
              PopupMenuItem(
                  value: 'delete',
                  child: Row(children: [
                    Icon(Icons.delete_outline, size: 18, color: AppTheme.errorText),
                    SizedBox(width: 8),
                    Text('Delete', style: TextStyle(color: AppTheme.errorText)),
                  ])),
            ],
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════
// Style Editor Bottom Sheet
// ═══════════════════════════════════════════════

class _StyleEditorSheet extends StatefulWidget {
  final LayerModel layer;
  final List<String> propKeys;
  final bool isNew;
  const _StyleEditorSheet(
      {required this.layer,
      required this.propKeys,
      required this.isNew});

  @override
  State<_StyleEditorSheet> createState() => _StyleEditorSheetState();
}

class _StyleEditorSheetState extends State<_StyleEditorSheet> {
  late TextEditingController _nameCtrl;
  late LayerStyle _style;
  String? _labelField;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.layer.name);
    _style = widget.layer.style;
    _labelField = widget.layer.labelField;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.78,
      maxChildSize: 0.94,
      minChildSize: 0.45,
      builder: (_, scrollCtrl) => Container(
        decoration: BoxDecoration(
          color: AppTheme.cardBackground,
          borderRadius:
              const BorderRadius.vertical(top: Radius.circular(20)),
        ),
        child: Column(
          children: [
            // Handle
            Container(
              margin: const EdgeInsets.only(top: 12, bottom: 4),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.borderColor,
                  borderRadius: BorderRadius.circular(2)),
            ),
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
              child: Row(children: [
                Icon(widget.layer.geometryIcon,
                    color: AppTheme.primaryText, size: 22),
                const SizedBox(width: 10),
                Text(widget.isNew ? 'New Layer' : 'Edit Layer',
                    style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.textPrimary)),
                const Spacer(),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel')),
              ]),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollCtrl,
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  // Name
                  const StyleSectionLabel('Layer Name'),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                        hintText: 'Enter layer name', isDense: true),
                  ),

                  const SizedBox(height: 20),
                  const StyleSectionLabel('Geometry Type'),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: AppTheme.inputBackground,
                        borderRadius: BorderRadius.circular(8)),
                    child: Row(children: [
                      Icon(widget.layer.geometryIcon,
                          size: 18, color: AppTheme.textPrimary),
                      const SizedBox(width: 8),
                      Text(widget.layer.geometryType,
                          style: TextStyle(color: AppTheme.textPrimary)),
                    ]),
                  ),

                  const SizedBox(height: 20),
                  StyleEditorFields(
                    style: _style,
                    geometry:
                        styleGeometryForLayer(widget.layer.geometryType),
                    limits: layerStyleLimits,
                    onChanged: (s) => setState(() => _style = s),
                  ),

                  if (widget.propKeys.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const StyleSectionLabel('Label Field'),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      value: _labelField,
                      decoration: const InputDecoration(
                          hintText: 'None (no labels)',
                          isDense: true),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('None')),
                        ...widget.propKeys.map((k) =>
                            DropdownMenuItem<String?>(
                                value: k, child: Text(k))),
                      ],
                      onChanged: (v) =>
                          setState(() => _labelField = v),
                    ),
                  ],

                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: () {
                      final name = _nameCtrl.text.trim();
                      if (name.isEmpty) return;
                      Navigator.pop(
                          context,
                          widget.layer.copyWith(
                            name: name,
                            style: _style,
                            labelField: _labelField,
                            clearLabelField: _labelField == null,
                          ));
                    },
                    style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        minimumSize: const Size.fromHeight(52),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16))),
                    child: Text(
                        widget.isNew ? 'Add Layer' : 'Save Changes',
                        style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// Reusable sub-widgets
// ─────────────────────────────────────────────

class _TypeBadge extends StatelessWidget {
  final String type;
  final Color color;
  const _TypeBadge({required this.type, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding:
            const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8)),
        child: Text(type.toUpperCase(),
            style: TextStyle(
                fontSize: 11,
                color: AppTheme.readable(color),
                fontWeight: FontWeight.w600)),
      );
}
