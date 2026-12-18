import 'package:flutter/material.dart';
import '../../models/cloud_project_model.dart';
import '../../models/project_model.dart';
import '../../services/cloud_project_service.dart';
import '../../services/storage_service.dart';
import '../../theme/app_theme.dart';

import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
import '../common/template_parts.dart';
import 'project_list_header.dart';

/// Layar penuh "From server" (gaya template): daftar project dari cloud,
/// pilih mana yang ditambahkan ke HP. Nilai kembali: jumlah project yang
/// ditambahkan.
class CloudProjectDialog extends StatefulWidget {
  /// Untuk test: ambil project cloud (bawaan
  /// [CloudProjectService.fetchCloudProjects]).
  final Future<CloudProjectResponse?> Function()? fetchCloudProjects;

  /// Untuk test: project lokal untuk cek duplikat (bawaan
  /// [StorageService.loadProjects]).
  final Future<List<Project>> Function()? loadLocalProjects;

  /// Untuk test: simpan lokal (bawaan [StorageService.saveProject]).
  final Future<void> Function(Project project)? saveProject;

  const CloudProjectDialog({
    super.key,
    this.fetchCloudProjects,
    this.loadLocalProjects,
    this.saveProject,
  });

  @override
  State<CloudProjectDialog> createState() => _CloudProjectDialogState();
}

class _CloudProjectDialogState extends State<CloudProjectDialog> {
  final CloudProjectService _cloudService = CloudProjectService();
  final StorageService _storageService = StorageService();
  final _searchController = TextEditingController();

  bool _isLoading = true;
  String? _errorMessage;
  List<CloudProject> _cloudProjects = [];
  List<CloudProject> _filteredProjects = [];
  final Set<String> _selectedIds = {};
  List<Project> _existingProjects = [];

  @override
  void initState() {
    super.initState();
    _loadCloudProjects();
    _searchController.addListener(_filterProjects);
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _filterProjects() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      if (query.isEmpty) {
        _filteredProjects = _cloudProjects;
      } else {
        _filteredProjects = _cloudProjects.where((project) {
          return project.name.toLowerCase().contains(query) ||
                 project.description.toLowerCase().contains(query) ||
                 project.createdBy.toLowerCase().contains(query);
        }).toList();
      }
    });
  }

  Future<void> _loadCloudProjects() async {
    logDebug('🚀 CloudProjectDialog: Starting to load projects...', tag: 'CLOUD');

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Load existing projects untuk check duplikasi
      _existingProjects =
          await (widget.loadLocalProjects ?? _storageService.loadProjects)();
      logDebug('📂 Loaded ${_existingProjects.length} existing projects', tag: 'CLOUD');

      // Fetch dari cloud menggunakan endpoint yang sama dengan sync
      logDebug('☁️ Fetching from cloud...', tag: 'CLOUD');
      final response =
          await (widget.fetchCloudProjects ?? _cloudService.fetchCloudProjects)();
      if (!mounted) return;

      logDebug('📬 Response received: ${response != null ? 'success=${response.success}' : 'null'}', tag: 'CLOUD');

      if (response != null && response.success) {
        logDebug('✅ Success! Got ${response.data.length} cloud projects', tag: 'CLOUD');
        if (response.data.isEmpty) {
          logWarn('⚠️ No projects available from cloud', tag: 'CLOUD');
        }
        setState(() {
          _cloudProjects = response.data;
          _filteredProjects = response.data;
          _isLoading = false;
        });
        // Teks cari yang tersisa (mis. Retry) tetap berlaku.
        if (_searchController.text.isNotEmpty) _filterProjects();
      } else {
        final errorMsg = response?.message ?? 'Failed to load projects from cloud';
        logError('❌ Error: $errorMsg', tag: 'CLOUD');

        setState(() {
          _errorMessage = errorMsg;
          _isLoading = false;
        });
      }
    } catch (e, stackTrace) {
      logError('❌ Exception loading cloud projects: $e', tag: 'CLOUD');
      logDebug('Stack trace: $stackTrace', tag: 'CLOUD');
      if (!mounted) return;

      setState(() {
        _errorMessage = loggedErrorMessage('Could not load cloud projects', e, tag: 'PROJECT');
        _isLoading = false;
      });
    }
  }

  bool _isAlreadyAdded(CloudProject cloudProject) {
    // Check berdasarkan ID project
    return _existingProjects.any((p) => p.id == cloudProject.id);
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
      } else {
        _selectedIds.add(id);
      }
    });
  }

  Future<void> _addSelectedProjects() async {
    if (_selectedIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one project')),
      );
      return;
    }

    // Show loading
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: Card(
          child: Padding(
            padding: EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('Adding projects...'),
              ],
            ),
          ),
        ),
      ),
    );

    try {
      int addedCount = 0;

      for (final id in _selectedIds) {
        final cloudProject = _cloudProjects.firstWhere((p) => p.id == id);

        // Skip jika sudah ada
        if (_isAlreadyAdded(cloudProject)) {
          continue;
        }

        // Ditandai SUDAH synced; aturan project ikut tersimpan.
        final project = cloudProject.toProject();

        await (widget.saveProject ?? _storageService.saveProject)(project);
        addedCount++;
      }

      // Close loading dialog
      if (mounted) {
        Navigator.pop(context);

        // Close this dialog dan return success
        Navigator.pop(context, addedCount);
      }
    } catch (e) {
      // Close loading dialog
      if (mounted) {
        Navigator.pop(context);

        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loggedErrorMessage('Could not add the projects', e, tag: 'PROJECT'))),
        );
      }
    }
  }

  /// Chip collector: 2 pertama + "+sisa".
  Widget _buildCollectorsRow(List<String> collectors, bool isGrayed) {
    const maxVisible = 2;
    final visible = collectors.take(maxVisible).toList();
    final overflow = collectors.length - maxVisible;
    final color = isGrayed ? AppTheme.textSecondary : AppTheme.primaryGreen;

    Widget chip(String text) => Container(
          margin: const EdgeInsets.only(right: 4),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color.lerp(color, Colors.black, 0.3),
            ),
          ),
        );

    return Row(
      children: [
        Icon(Icons.group_outlined, size: 14, color: color),
        const SizedBox(width: 4),
        for (final name in visible) Flexible(child: chip(name)),
        if (overflow > 0) chip('+$overflow'),
      ],
    );
  }

  IconData _getGeometryIconData(String type) {
    switch (type.toLowerCase()) {
      case 'point':
        return Icons.place;
      case 'line':
        return Icons.timeline;
      case 'polygon':
        return Icons.crop_square;
      default:
        return Icons.place;
    }
  }

  Color _getGeometryColor(String type) {
    switch (type.toLowerCase()) {
      case 'point':
        return AppTheme.pointColor; // Red
      case 'line':
        return AppTheme.lineColor; // Blue
      case 'polygon':
        return AppTheme.polygonColor; // Green
      default:
        return AppTheme.pointColor;
    }
  }

  /// "polygon" → "Polygon".
  String _typeLabel(String type) => type.isEmpty
      ? type
      : '${type[0].toUpperCase()}${type.substring(1).toLowerCase()}';

  @override
  Widget build(BuildContext context) {
    final hasList = !_isLoading && _cloudProjects.isNotEmpty;
    return Dialog.fullscreen(
      backgroundColor: AppTheme.scaffoldBackground,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'From server', close: true),
        body: Column(
          children: [
            if (hasList)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: ProjectSearchField(
                  controller: _searchController,
                  onChanged: (_) {},
                ),
              ),
            Expanded(child: _buildContent()),
          ],
        ),
        bottomNavigationBar: hasList ? _buildSelectionBar() : null,
      ),
    );
  }

  /// "N selected" + Add Selected (batal = tombol tutup di AppBar).
  Widget _buildSelectionBar() {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: AppTheme.cardBackground,
          border: Border(top: BorderSide(color: AppTheme.borderColor)),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${_selectedIds.length} selected',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  color: AppTheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.icon(
              onPressed: _selectedIds.isEmpty ? null : _addSelectedProjects,
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text('Add Selected',
                  style: TextStyle(fontWeight: FontWeight.w700)),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryGreen,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _centered(List<Widget> children) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: children,
          ),
        ),
      );

  Widget _buildContent() {
    if (_isLoading) {
      return _centered(const [
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('Loading projects from cloud...'),
      ]);
    }

    if (_errorMessage != null) {
      return _centered([
        Icon(Icons.error_outline, size: 64, color: AppTheme.errorText),
        const SizedBox(height: 16),
        Text(
          _errorMessage!,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _loadCloudProjects,
          icon: const Icon(Icons.refresh),
          label: const Text('Retry'),
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ]);
    }

    if (_cloudProjects.isEmpty) {
      return _centered([
        Icon(Icons.cloud_off, size: 64, color: AppTheme.textSecondary),
        const SizedBox(height: 16),
        const Text(
          'No projects available',
          style: TextStyle(fontSize: 16),
        ),
      ]);
    }

    if (_filteredProjects.isEmpty && _searchController.text.isNotEmpty) {
      return _centered([
        Icon(Icons.search_off, size: 48, color: AppTheme.textSecondary),
        const SizedBox(height: 12),
        Text(
          'No projects found for "${_searchController.text}"',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: AppTheme.textSecondary),
        ),
      ]);
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      itemCount: _filteredProjects.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) =>
          _buildProjectCard(_filteredProjects[index]),
    );
  }

  Widget _buildProjectCard(CloudProject project) {
    final isSelected = _selectedIds.contains(project.id);
    final isAlreadyAdded = _isAlreadyAdded(project);
    final geometryColor = isAlreadyAdded
        ? AppTheme.textSecondary
        : _getGeometryColor(project.geometryType);
    final muted = isAlreadyAdded ? AppTheme.textSecondary : AppTheme.textPrimary;

    return TemplateCard(
      selected: isSelected,
      onTap: isAlreadyAdded ? null : () => _toggleSelection(project.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconTile(
            icon: _getGeometryIconData(project.geometryType),
            color: geometryColor,
            size: 48,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        project.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: muted,
                        ),
                      ),
                    ),
                    if (isAlreadyAdded) ...[
                      const SizedBox(width: 6),
                      const StatusPill(
                          label: 'Added', color: AppTheme.primaryGreen),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${_typeLabel(project.geometryType)} · by ${project.createdBy}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5, color: AppTheme.textSecondary),
                ),
                if (project.description.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    project.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12, color: AppTheme.textSecondary),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  '${project.formFields.length} fields · ${project.dataCount} data',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
                // Collectors row
                if (project.collectors.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  _buildCollectorsRow(project.collectors, isAlreadyAdded),
                ],
              ],
            ),
          ),
          const SizedBox(width: 4),
          Checkbox(
            value: isAlreadyAdded ? true : isSelected,
            onChanged: isAlreadyAdded
                ? null
                : (value) {
                    _toggleSelection(project.id);
                  },
            activeColor: AppTheme.primaryGreen,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
