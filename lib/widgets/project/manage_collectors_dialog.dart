import 'dart:async';
import 'package:flutter/material.dart';
import '../../models/project_model.dart';
import '../../services/collector_service.dart';
import '../../services/storage_service.dart';
import '../../services/sync_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/ui_feedback.dart';
import '../common/template_parts.dart';

/// Layar penuh "Collectors" (template) untuk melihat dan mengelola collector
/// suatu project.
/// - Hanya created_by yang boleh add/remove collector.
/// - Penambahan hanya dari hasil search API (tidak bisa input manual).
/// - Nilai kembali: project yang diperbarui (setelah Save), selain itu null.
class ManageCollectorsDialog extends StatefulWidget {
  final Project project;
  final String currentUsername;

  /// Untuk test: cari user (bawaan [CollectorService.searchUsers]).
  final Future<List<UserSearchResult>> Function(String query)? searchUsers;

  /// Untuk test: simpan ke server (bawaan [CollectorService.updateCollectors]).
  final Future<CollectorUpdateResult> Function(
      String projectId, List<String> collectors)? updateCollectors;

  /// Untuk test: simpan lokal (bawaan [StorageService.saveProject]).
  final Future<void> Function(Project project)? saveProject;

  /// Untuk test: kirim project ke server (bawaan [SyncService.syncProject]),
  /// dipakai bila server belum mengenal project ini (404).
  final Future<SyncResult> Function(Project project)? syncProject;

  const ManageCollectorsDialog({
    super.key,
    required this.project,
    required this.currentUsername,
    this.searchUsers,
    this.updateCollectors,
    this.saveProject,
    this.syncProject,
  });

  @override
  State<ManageCollectorsDialog> createState() => _ManageCollectorsDialogState();
}

class _ManageCollectorsDialogState extends State<ManageCollectorsDialog> {
  final CollectorService _collectorService = CollectorService();
  final StorageService _storageService = StorageService();
  final TextEditingController _searchController = TextEditingController();

  // Working copy yang bisa dimodifikasi
  late List<String> _currentCollectors;

  // Hasil search API
  List<UserSearchResult> _searchResults = [];
  bool _isSearching = false;
  String? _searchError;

  // State simpan
  bool _isSaving = false;

  // Debounce timer
  Timer? _debounceTimer;

  bool get _canManage => _same(widget.currentUsername, widget.project.createdBy);

  static bool _same(String? a, String? b) =>
      (a ?? '').trim().toLowerCase() == (b ?? '').trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    // Buat working copy dari collectors saat ini
    _currentCollectors = List<String>.from(widget.project.collectors);
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim();

    // Reset hasil kalau kosong
    if (query.isEmpty) {
      _debounceTimer?.cancel();
      setState(() {
        _searchResults = [];
        _searchError = null;
        _isSearching = false;
      });
      return;
    }

    // Debounce 500ms
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 500), () {
      _doSearch(query);
    });
  }

  Future<void> _doSearch(String query) async {
    setState(() {
      _isSearching = true;
      _searchError = null;
    });

    try {
      final results =
          await (widget.searchUsers ?? _collectorService.searchUsers)(query);
      if (mounted) {
        setState(() {
          _searchResults = results;
          _isSearching = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _searchError = loggedErrorMessage('Could not search users', e, tag: 'PROJECT');
          _isSearching = false;
        });
      }
    }
  }

  bool _isCollector(String username) =>
      _currentCollectors.any((c) => _same(c, username));

  void _addCollector(String username) {
    if (_isCollector(username)) {
      // Sudah ada
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$username is already a collector'),
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 2),
        ),
      );
      return;
    }
    setState(() {
      _currentCollectors.add(username);
    });
  }

  void _removeCollector(String username) {
    setState(() {
      _currentCollectors.removeWhere((c) => _same(c, username));
    });
  }

  bool get _hasChanges {
    final original = List<String>.from(widget.project.collectors)..sort();
    final current = List<String>.from(_currentCollectors)..sort();
    return original.join(',') != current.join(',');
  }

  Future<CollectorUpdateResult> _sendCollectors() =>
      (widget.updateCollectors ?? _collectorService.updateCollectors)(
        widget.project.id,
        _currentCollectors,
      );

  Future<void> _saveChanges() async {
    setState(() => _isSaving = true);

    var result = await _sendCollectors();

    // Project yang belum pernah di-sync belum ada di server (404): kirim
    // project-nya dulu, lalu ulangi sekali. Collectors tidak ikut payload sync
    // project, jadi tanpa ini pilihan collectors hilang.
    if (result.isNotOnServer) {
      final sync = await (widget.syncProject ?? SyncService().syncProject)(
          widget.project);
      if (!mounted) return;
      if (!sync.success) {
        setState(() => _isSaving = false);
        _showError('Collectors not saved: the project could not be uploaded '
            '(${sync.message}). Try again when you are online.');
        return;
      }
      result = await _sendCollectors();
    }

    if (!mounted) return;

    if (result.success) {
      // Update local storage
      final updatedProject = widget.project.copyWith(
        collectors: _currentCollectors,
        updatedAt: DateTime.now(),
      );
      await (widget.saveProject ?? _storageService.saveProject)(updatedProject);
      if (!mounted) return;

      setState(() => _isSaving = false);
      Navigator.of(context).pop(updatedProject); // Return updated project
    } else {
      setState(() => _isSaving = false);
      _showError(result.message ?? 'Failed to update collectors');
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(child: Text(message)),
          ],
        ),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 4),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppTheme.scaffoldBackground,
      child: Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(
          context,
          title: 'Collectors',
          close: true,
          actions: [
            if (!_canManage)
              const Padding(
                padding: EdgeInsets.only(right: 16),
                child: Center(
                  child: StatusPill(
                      label: 'View only', color: AppTheme.textSecondary),
                ),
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text.rich(
              TextSpan(
                text: 'People who can add data to ',
                children: [
                  TextSpan(
                    text: widget.project.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                  const TextSpan(text: '.'),
                ],
              ),
              style: const TextStyle(
                fontSize: 14.5,
                height: 1.4,
                color: AppTheme.textSecondary,
              ),
            ),
            if (_canManage) ...[
              const SizedBox(height: 14),
              _buildSearchSection(),
            ],
            const SizedBox(height: 18),
            Text(
              'COLLECTORS · ${_currentCollectors.length}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.8,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 10),
            if (_currentCollectors.isEmpty)
              TemplateCard(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: Column(
                  children: [
                    Icon(Icons.person_off_outlined,
                        size: 32, color: Colors.grey[400]),
                    const SizedBox(height: 6),
                    Text(
                      'No collectors yet',
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                  ],
                ),
              )
            else
              for (final username in _currentCollectors)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildCollectorTile(username),
                ),
          ],
        ),
        bottomNavigationBar: _canManage ? _buildSaveBar() : null,
      ),
    );
  }

  Widget _buildCollectorTile(String username) {
    final isCreator = _same(username, widget.project.createdBy);
    final isMe = _same(username, widget.currentUsername);
    final subtitle = [
      if (isCreator) 'Project owner',
      if (isMe) 'you',
    ].join(' · ');

    return TemplateCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          InitialsAvatar(
            name: username,
            color: isCreator ? AppTheme.warningColor : AppTheme.primaryGreen,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  username,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusPill(
            label: isCreator ? 'Owner' : 'Collector',
            color: AppTheme.textSecondary,
          ),
          if (_canManage && !isCreator)
            IconButton(
              icon: const Icon(Icons.remove_circle_outline, size: 22),
              color: AppTheme.errorColor,
              tooltip: 'Remove collector',
              onPressed: () => _removeCollector(username),
            ),
        ],
      ),
    );
  }

  Widget _buildSearchSection() {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: Colors.grey.shade300),
    );
    final query = _searchController.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _searchController,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Search username to add…',
            prefixIcon: _isSearching
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : const Icon(Icons.search_rounded,
                    color: AppTheme.textSecondary),
            suffixIcon: query.isNotEmpty
                ? IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => _searchController.clear(),
                  )
                : null,
            filled: true,
            fillColor: AppTheme.cardBackground,
            contentPadding: const EdgeInsets.symmetric(vertical: 16),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide:
                  const BorderSide(color: AppTheme.primaryGreen, width: 2),
            ),
          ),
        ),

        // Info hint
        if (query.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8, left: 4),
            child: Text(
              'Type to search users. Only users from search results can be added.',
              style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
            ),
          ),

        // Error
        if (_searchError != null)
          Padding(
            padding: const EdgeInsets.only(top: 8, left: 4),
            child: Text(
              _searchError!,
              style: const TextStyle(fontSize: 12, color: AppTheme.errorColor),
            ),
          ),

        // Search results
        if (_searchResults.isNotEmpty && query.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final user in _searchResults)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _buildResultTile(user),
            ),
        ],

        // No results
        if (_searchResults.isEmpty &&
            !_isSearching &&
            query.isNotEmpty &&
            _searchError == null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Center(
              child: Text(
                'No users found for "$query"',
                style: const TextStyle(
                    fontSize: 13, color: AppTheme.textSecondary),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildResultTile(UserSearchResult user) {
    final alreadyAdded = _isCollector(user.username);
    final name = user.displayName;
    return TemplateCard(
      onTap: alreadyAdded ? null : () => _addCollector(user.username),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          InitialsAvatar(name: name, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: alreadyAdded
                        ? AppTheme.textSecondary
                        : AppTheme.textPrimary,
                  ),
                ),
                if (name != user.username)
                  Text(
                    '@${user.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (alreadyAdded)
            const StatusPill(label: 'Added', color: AppTheme.primaryGreen)
          else
            FilledButton(
              onPressed: () => _addCollector(user.username),
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primaryGreen,
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('Add',
                  style: TextStyle(fontWeight: FontWeight.w700)),
            ),
        ],
      ),
    );
  }

  /// Bar bawah: status perubahan + satu tombol Save penuh (template). Batal
  /// = tombol tutup di AppBar.
  Widget _buildSaveBar() {
    final hasChanges = _hasChanges;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        decoration: BoxDecoration(
          color: AppTheme.cardBackground,
          border: Border(top: BorderSide(color: Colors.grey.shade200)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasChanges)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Unsaved changes',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.orange[800],
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (!hasChanges || _isSaving) ? null : _saveChanges,
                icon: _isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.save_outlined, size: 20),
                label: Text(_isSaving ? 'Saving...' : 'Save Changes',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
