import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/form_field_model.dart';
import '../../utils/field_values.dart';
import '../../widgets/sync/conflict_sheet.dart';
import '../../models/assignment.dart';
import '../../models/feature_style.dart';
import '../../models/geo_data_model.dart';
import '../../models/layer_model.dart';
import '../../models/project_model.dart';
import '../../services/assignments/assignment_source.dart';
import '../../services/auto_sync_service.dart';
import '../../services/geometry_edit.dart';
import '../../services/project_rules.dart';
import '../../services/photo_sync_service.dart';
import '../../services/settings_service.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
import '../../widgets/dynamic_form.dart';
import '../../widgets/collection/accuracy_summary.dart';
import '../../widgets/map/tools/measure_math.dart';
import '../../widgets/style/feature_style_section.dart';
import 'geometry_editor_screen.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/common/modal_parts.dart';

/// Edit atribut DAN geometri record (koreksi vertex lewat crosshair) — dulu
/// hanya atribut, sehingga titik yang salah harus dihapus & diambil ulang di
/// lokasi.
class EditGeoDataScreen extends StatefulWidget {
  final GeoData geoData;
  final Project project;

  /// Untuk test; default [StorageService].
  final StorageService? storageService;

  /// Untuk test; default [AssignmentSource.byProject].
  final Future<Assignment?> Function(String projectId)? loadAssignment;

  const EditGeoDataScreen({
    Key? key,
    required this.geoData,
    required this.project,
    this.storageService,
    this.loadAssignment,
  }) : super(key: key);

  @override
  State<EditGeoDataScreen> createState() => _EditGeoDataScreenState();
}

/// Record dasar untuk menyimpan edit yang dimulai dari [opened], bila [latest] sudah tersimpan.
/// Isi sama (mis. auto-sync mengunggahnya selama diedit): pakai [latest], supaya versi servernya
/// ikut. Isi berbeda (perubahan server masuk selama diedit): versi lama dipertahankan, supaya
/// server mengembalikan konflik dan perubahan itu tidak tertimpa diam-diam.
@visibleForTesting
GeoData editBase(GeoData opened, GeoData? latest, Project project) {
  if (latest == null) return opened;
  final same = conflictChangeSummary(opened, latest, project).isEmpty &&
      jsonEncode(featureStyleToJson(opened.style)) == jsonEncode(featureStyleToJson(latest.style));
  if (same) return latest;
  // Belum pernah melihat versi server: waktu dibuat pasti lebih lama dari versi itu.
  return latest.serverUpdatedAt != null && opened.serverUpdatedAt == null
      ? opened.copyWith(serverUpdatedAt: opened.createdAt)
      : opened;
}

class _EditGeoDataScreenState extends State<EditGeoDataScreen> {
  late final StorageService _storageService =
      widget.storageService ?? StorageService();
  final _formKey = GlobalKey<FormState>();
  final DynamicFormController _formController = DynamicFormController();
  late Map<String, dynamic> _formData;
  late List<GeoPoint> _points;

  /// Style feature (null = ikut default Settings).
  LayerStyle? _style;
  bool _isSaving = false;

  /// ID target tugas yang dikerjakan titik ini: tidak bisa diganti dari form.
  Map<String, dynamic> _locked = const {};

  /// User sudah mengisi sesuatu; form sendiri bisa melengkapi nilai kosong tanpa disentuh.
  bool _touched = false;

  bool get _hasChanges =>
      _geometryChanged ||
      (_touched && _answers(_formData) != _answers(widget.geoData.formData)) ||
      jsonEncode(featureStyleToJson(_style)) !=
          jsonEncode(featureStyleToJson(widget.geoData.style));

  String _answers(Map<String, dynamic> data) => jsonEncode([
        for (final f in widget.project.formFields)
          f.type == FieldType.photo
              ? '${data[f.label] ?? ''}'.replaceAll('[]', '')
              : displayFieldValue(f, data[f.label]).trim(),
      ]);

  bool get _geometryChanged =>
      !GeometryEditSession.samePositions(_points, widget.geoData.points);

  @override
  void initState() {
    super.initState();
    _formData = Map<String, dynamic>.from(widget.geoData.formData);
    _points = List.of(widget.geoData.points);
    _style = widget.geoData.style;
    _lockTargetCode();
  }

  Future<void> _lockTargetCode() async {
    if (widget.geoData.targetId == null) return;
    final assignment = await (widget.loadAssignment ??
        const AssignmentSource().byProject)(widget.project.id);
    final code = _formData[assignment?.codeField];
    if (code != null && mounted) setState(() => _locked = {assignment!.codeField: code});
  }

  Future<void> _editGeometry() async {
    final result = await Navigator.push<List<GeoPoint>>(
      context,
      MaterialPageRoute(
        builder: (_) => GeometryEditorScreen(
          type: widget.project.geometryType,
          points: _points,
          minAccuracy: widget.project.minAccuracy,
        ),
      ),
    );
    if (result != null && mounted) setState(() => _points = result);
  }

  Future<void> _saveChanges() async {
    // onSaved DynamicForm mengisi _formData.
    _formKey.currentState?.save();
    final formValid = _formKey.currentState?.validate() ?? true;
    final issues = formFieldIssues(widget.project.formFields, _formData);
    if (issues.isNotEmpty || !formValid) {
      if (issues.isNotEmpty) _formController.scrollTo(issues.first.field.label);
      showInfoFeedback(
        context,
        issues.isEmpty
            ? 'Some fields need attention.'
            : '"${issues.first.field.label}" ${issues.first.message}'
                '${issues.length > 1 ? ' (+${issues.length - 1} more)' : ''}.',
        warning: true,
      );
      return;
    }
    final minPoints =
        GeometryEditSession.minPoints(widget.project.geometryType);
    if (_points.length < minPoints) {
      showInfoFeedback(context,
          'This ${widget.project.geometryType.name} needs at least $minPoints points.',
          warning: true);
      return;
    }

    // Kombinasi unik: dicek hanya bila edit mengubah kuncinya (duplikat lama
    // tetap bisa diedit).
    if (uniqueKeyChanged(widget.project, widget.geoData.formData, _formData)) {
      final records = await _storageService.loadGeoDataAttributes(
          projectId: widget.project.id);
      if (!mounted) return;
      if (findDuplicate(widget.project, _formData, records,
              excludeId: widget.geoData.id) !=
          null) {
        showInfoFeedback(context, duplicateMessage(widget.project, _formData),
            warning: true, duration: const Duration(seconds: 5));
        return;
      }
    }

    setState(() => _isSaving = true);
    try {
      // Foto yang diunggah auto-sync selama user mengedit: pertahankan
      // serverKey-nya (form ini berangkat dari snapshot saat layar dibuka).
      final latest = await _storageService.getGeoDataById(widget.geoData.id);
      final formData = latest == null
          ? _formData
          : PhotoSyncService.mergeUploadedPhotoKeys(
              _formData, latest.formData, widget.project);
      final updatedGeoData = editBase(widget.geoData, latest, widget.project).copyWith(
        formData: formData,
        points: _points,
        updatedAt: DateTime.now(),
        isSynced: false, // ada perubahan → perlu diunggah ulang
        style: _style,
        clearStyle: _style == null,
      ).withFormVersion(widget.project.formVersionForNewRecord);
      await _storageService.saveGeoData(updatedGeoData);
      AutoSyncService.instance.recordSaved();
      logInfo(
          'Edited record ${widget.geoData.id} in "${widget.project.name}"'
          '${_geometryChanged ? ' (geometry ${widget.geoData.points.length} → ${_points.length} points)' : ''}',
          tag: 'EDIT');
      if (!mounted) return;
      Navigator.pop(context, true); // true → layar sebelumnya memuat ulang
      showInfoFeedback(context, 'Changes saved', success: true,
          duration: const Duration(seconds: 2));
    } catch (e, st) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      showErrorFeedback(context, 'Could not save the changes',
          error: e, stack: st, tag: 'EDIT');
    }
  }

  Future<bool> _confirmDiscard() async {
    final discard = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppAlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your changes to this record have not been saved.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    return discard == true;
  }

  String _measurement() {
    final settings = SettingsService().settings;
    final pts = _points.map((p) => LatLng(p.latitude, p.longitude)).toList();
    switch (widget.project.geometryType) {
      case GeometryType.point:
        if (pts.isEmpty) return '-';
        return '${pts.first.latitude.toStringAsFixed(6)}, '
            '${pts.first.longitude.toStringAsFixed(6)}';
      case GeometryType.line:
        return settings.formatDistance(polylineLengthMeters(pts));
      case GeometryType.polygon:
        return settings.formatArea(polygonAreaSqMeters(pts));
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.project.geometryType;
    return PopScope(
      canPop: !_hasChanges || _isSaving,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) Navigator.pop(context);
      },
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(
          context,
          title: 'Edit record',
          actions: [
            if (_isSaving)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: TileIconButton(
                  icon: Icons.check_rounded,
                  onPressed: _saveChanges,
                  tooltip: 'Save changes',
                ),
              ),
          ],
        ),
        body: ContentWidth(child: Form(
          key: _formKey,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(AppTheme.spacingMedium),
                  children: [
                    // Geometri (bisa dikoreksi)
                    Container(
                      padding: const EdgeInsets.all(16),
                      margin: const EdgeInsets.only(bottom: 20),
                      decoration: BoxDecoration(
                        color: AppTheme.cardBackground,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: _geometryChanged
                                ? AppTheme.warningColor
                                : AppTheme.borderColor),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.location_on,
                                  color: AppTheme.primaryText, size: 20),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Geometry',
                                  style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700),
                                ),
                              ),
                              if (_geometryChanged)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: AppTheme.warningColor.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text('Edited. Not saved yet',
                                      style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.warningText)),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildInfoItem(
                                    'Type', type.name.toUpperCase()),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: _buildInfoItem(
                                    'Points', '${_points.length}'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          _buildInfoItem(
                            switch (type) {
                              GeometryType.point => 'Coordinates',
                              GeometryType.line => 'Length',
                              GeometryType.polygon => 'Area',
                            },
                            _measurement(),
                          ),
                          const SizedBox(height: 12),
                          _buildInfoItem(
                            'Collected',
                            '${_formatDate(widget.geoData.createdAt)}'
                                '${widget.geoData.collectedBy == null ? '' : ' by ${widget.geoData.collectedBy}'}',
                          ),
                          const SizedBox(height: 14),
                          // Lokasi dari penugasan tidak bisa digeser.
                          if (_points.any((p) => p.fromTarget))
                            Text('Location set by the assignment.',
                                style: TextStyle(color: AppTheme.textSecondary))
                          else SizedBox(
                            width: double.infinity,
                            child: OutlinedButton.icon(
                              onPressed: _isSaving ? null : _editGeometry,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                foregroundColor: AppTheme.primaryText,
                              ),
                              icon: const Icon(Icons.edit_location_alt_rounded),
                              label: Text(type == GeometryType.point
                                  ? 'Move the point'
                                  : 'Correct points on the map'),
                            ),
                          ),
                        ],
                      ),
                    ),

                    AccuracySummary(
                      geometryType: widget.project.geometryType,
                      points: _points,
                      limit: widget.project.minAccuracy,
                    ),
                    RequiredFieldsProgress(
                      fields: widget.project.formFields,
                      data: _formData,
                    ),
                    // Tanpa projectId: nilai yang di-pin untuk koleksi baru
                    // TIDAK boleh menimpa nilai record yang sedang diedit.
                    DynamicForm(
                      formFields: widget.project.formFields,
                      initialData: _formData,
                      lockedValues: _locked,
                      controller: _formController,
                      onSaved: (data) => _formData = data,
                      onChanged: () {
                        if (mounted) setState(() => _touched = true);
                      },
                      username: widget.geoData.collectedBy,
                      latitude:
                          _points.isNotEmpty ? _points.first.latitude : null,
                      longitude:
                          _points.isNotEmpty ? _points.first.longitude : null,
                    ),

                    const SizedBox(height: 16),
                    FeatureStyleSection(
                      geometryType: widget.project.geometryType,
                      style: _style,
                      defaultStyle: defaultFeatureStyle(
                          widget.project.geometryType,
                          SettingsService().settings),
                      onChanged: (style) => setState(() => _style = style),
                    ),

                    const SizedBox(height: 100), // ruang untuk tombol
                  ],
                ),
              ),

              // Save Button
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppTheme.cardBackground,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 8,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: SafeArea(
                  top: false,
                  child: ElevatedButton(
                    onPressed: _isSaving ? null : _saveChanges,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: AppTheme.borderColor,
                      disabledForegroundColor: AppTheme.textSecondary,
                      minimumSize: const Size(0, 52),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isSaving
                        ? const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              ),
                              SizedBox(width: 12),
                              Text(
                                'Saving…',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          )
                        : const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.save_outlined, size: 22),
                              SizedBox(width: 8),
                              Text(
                                'Save changes',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ],
          ),
        )),
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: AppTheme.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}
