import 'package:flutter/material.dart';
import 'dart:io';
import '../../models/basemap_model.dart';
import '../../services/basemap/pdf_tile_source.dart';
import '../../services/basemap_service.dart';
import '../../services/tile_cache_sqlite_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/connectivity/connectivity_indicator.dart';

import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
class CacheManagementScreen extends StatefulWidget {
  /// Untuk test: info cache per basemap (bawaan dari SQLite cache tile).
  final Future<CacheInfo> Function(Basemap basemap)? loadCacheInfo;

  const CacheManagementScreen({super.key, this.loadCacheInfo});

  @override
  State<CacheManagementScreen> createState() => _CacheManagementScreenState();
}

class _CacheManagementScreenState extends State<CacheManagementScreen> {
  final BasemapService _basemapService = BasemapService();
  final TileCacheSqliteService _cacheService = TileCacheSqliteService();
  
  List<Basemap> _basemaps = [];
  Map<String, CacheInfo> _cacheInfoMap = {};
  bool _isLoading = true;
  bool _isRefreshing = false;
  int _totalCacheSize = 0;
  int _totalTileCount = 0;

  @override
  void initState() {
    super.initState();
    _debugCache(); // Debug first to see what files exist
    _loadCacheData();
  }
  
  Future<void> _debugCache() async {
    await _cacheService.debugCacheDirectory();
  }

  Future<void> _loadCacheData() async {
    setState(() => _isLoading = true);
    
    try {
      final basemaps = await _basemapService.getBasemaps();
      final Map<String, CacheInfo> cacheMap = {};
      int totalSize = 0;
      int totalTiles = 0;
      
      logDebug('Loading cache data for ${basemaps.length} basemaps...', tag: 'TILE');
      
      for (var basemap in basemaps) {
        final info = await _getCacheInfo(basemap);
        cacheMap[basemap.id] = info;
        totalSize += info.sizeInBytes;
        totalTiles += info.tileCount;
        logDebug('${basemap.name}: ${_formatSize(info.sizeInBytes)}, ${info.tileCount} tiles', tag: 'TILE');
      }
      
      logDebug('Total cache: ${_formatSize(totalSize)}, $totalTiles tiles', tag: 'TILE');
      
      if (mounted) {
        setState(() {
          _basemaps = basemaps;
          _cacheInfoMap = cacheMap;
          _totalCacheSize = totalSize;
          _totalTileCount = totalTiles;
          _isLoading = false;
        });
      }
    } catch (e) {
      logWarn('Error loading cache data: $e', tag: 'TILE');
      if (mounted) {
        setState(() => _isLoading = false);
        _showError(loggedErrorMessage('Could not load the cache data', e, tag: 'TILE'));
      }
    }
  }

  Future<CacheInfo> _getCacheInfo(Basemap basemap) async {
    final load = widget.loadCacheInfo;
    if (load != null) return load(basemap);
    try {
      // Basemap PDF: cache tile tajam (dirender dari PDF saat zoom dekat).
      if (basemap.isPdfBasemap) {
        return await _cacheService
            .getCacheInfoIfExists(PdfTileSource.cacheIdFor(basemap.id));
      }
      return await _cacheService.getCacheInfo(basemap.id);
    } catch (e) {
      logWarn('Error getting cache info for ${basemap.name}: $e', tag: 'TILE');
      return CacheInfo(
        sizeInBytes: 0,
        tileCount: 0,
        lastModified: null,
        isShared: false,
      );
    }
  }

  Future<void> _refreshCache() async {
    setState(() => _isRefreshing = true);
    await _loadCacheData();
    setState(() => _isRefreshing = false);
    
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Row(
            children: [
              Icon(Icons.check_circle, color: Colors.white),
              SizedBox(width: 8),
              Text('Cache data refreshed'),
            ],
          ),
          backgroundColor: Colors.green,
        ),
      );
    }
  }

  Future<void> _clearCache(Basemap basemap) async {
    final isPdf = basemap.isPdfBasemap;
    final cacheInfo = _cacheInfoMap[basemap.id];
    if (cacheInfo == null || cacheInfo.sizeInBytes == 0) {
      _showError('No cache to clear for ${basemap.name}');
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear Cache'),
        content: Text(
          'Clear cached tiles for "${basemap.name}"?\n\n'
          'This will free up ${_formatSize(cacheInfo.sizeInBytes)} '
          'of storage. ${isPdf ? 'Tiles will be rendered again from the PDF when you zoom in.' : 'Tiles will be re-downloaded when needed.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      _showLoadingDialog('Clearing cache...');
      
      try {
        if (isPdf) {
          await _cacheService
              .deleteCacheDatabases(PdfTileSource.cachePrefixFor(basemap.id));
        } else {
          await _cacheService.clearCache(basemap.id, isPdfBasemap: false);
        }
        
        if (mounted) {
          Navigator.pop(context); // Close loading dialog
          
          // Wait a bit for file system to update
          await Future.delayed(const Duration(milliseconds: 500));
          
          // Reload cache data
          await _loadCacheData();
          
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.white),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Cache cleared for ${basemap.name}'),
                  ),
                ],
              ),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context); // Close loading dialog
          _showError(loggedErrorMessage('Could not clear the cache', e, tag: 'TILE'));
        }
      }
    }
  }

  Future<void> _clearAllCache() async {
    final tmsBasemaps = _basemaps.where((b) => !b.isPdfBasemap).toList();
    
    if (tmsBasemaps.isEmpty) {
      _showError('No TMS basemap cache to clear');
      return;
    }

    final tmsCacheSize = tmsBasemaps.fold<int>(
      0, 
      (sum, b) => sum + (_cacheInfoMap[b.id]?.sizeInBytes ?? 0),
    );

    if (tmsCacheSize == 0) {
      _showError('No TMS cache to clear');
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.orange),
            SizedBox(width: 12),
            Text('Clear All TMS Cache'),
          ],
        ),
        content: Text(
          'Clear all cached tiles for all TMS basemaps?\n\n'
          'This will free up ${_formatSize(tmsCacheSize)} of storage.\n\n'
          'Note: PDF basemap tiles are not affected; clear them one by one '
          'below.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorColor,
              foregroundColor: Colors.white,
            ),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      _showLoadingDialog('Clearing all TMS cache...');
      
      try {
        await _cacheService.clearAllTmsCache();
        
        if (mounted) {
          Navigator.pop(context); // Close loading dialog
          
          // Wait a bit for file system to update
          await Future.delayed(const Duration(milliseconds: 500));
          
          // Reload cache data
          await _loadCacheData();
          
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Row(
                children: [
                  Icon(Icons.check_circle, color: Colors.white),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text('All TMS cache cleared successfully'),
                  ),
                ],
              ),
              backgroundColor: Colors.green,
              duration: Duration(seconds: 2),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          Navigator.pop(context); // Close loading dialog
          _showError(loggedErrorMessage('Could not clear the cache', e, tag: 'TILE'));
        }
      }
    }
  }

  void _showLoadingDialog(String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 20),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  void _showError(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.error_outline, color: AppTheme.errorColor),
            SizedBox(width: 12),
            Text('Error'),
          ],
        ),
        content: Text(message),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(
        context,
        title: 'Cache Management',
        actions: [
          TileIconButton(
            icon: Icons.bug_report_outlined,
            onPressed: () async {
              await _cacheService.debugCacheDirectory();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Debug info printed to console'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
            tooltip: 'Debug Cache',
          ),
          const SizedBox(width: 8),
          _isRefreshing
              ? const Tooltip(
                  message: 'Refresh',
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                )
              : TileIconButton(
                  icon: Icons.refresh_rounded,
                  onPressed: _refreshCache,
                  tooltip: 'Refresh',
                ),
          const SizedBox(width: 8),
          const ConnectivityIndicator(showLabel: false, iconSize: 22),
          const SizedBox(width: 16),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              top: false,
              child: Column(
                children: [
                  _buildSummaryCard(),
                  Expanded(child: _buildCacheList()),
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryCard() {
    final tmsCacheSize = _basemaps
        .where((b) => !b.isPdfBasemap)
        .fold<int>(0, (sum, b) => sum + (_cacheInfoMap[b.id]?.sizeInBytes ?? 0));
    
    final pdfCacheSize = _basemaps
        .where((b) => b.isPdfBasemap)
        .fold<int>(0, (sum, b) => sum + (_cacheInfoMap[b.id]?.sizeInBytes ?? 0));

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      decoration: BoxDecoration(
        color: AppTheme.primaryGreen,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18.0),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBackground.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.storage,
                      color: AppTheme.cardBackground,
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Total Cache Storage',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _formatSize(_totalCacheSize),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              Container(
                height: 1,
                color: AppTheme.cardBackground.withOpacity(0.3),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _buildStatItem(
                      icon: Icons.map,
                      label: 'TMS Cache',
                      value: _formatSize(tmsCacheSize),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 40,
                    color: AppTheme.cardBackground.withOpacity(0.3),
                  ),
                  Expanded(
                    child: _buildStatItem(
                      icon: Icons.picture_as_pdf,
                      label: 'PDF Cache',
                      value: _formatSize(pdfCacheSize),
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 40,
                    color: AppTheme.cardBackground.withOpacity(0.3),
                  ),
                  Expanded(
                    child: _buildStatItem(
                      icon: Icons.grid_on,
                      label: 'Total Tiles',
                      value: _totalTileCount.toString(),
                    ),
                  ),
                ],
              ),
              if (tmsCacheSize > 0) ...[
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _clearAllCache,
                    icon: const Icon(Icons.delete_sweep),
                    label: const Text('Clear All TMS Cache',
                        style: TextStyle(fontWeight: FontWeight.w700)),
                    style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.cardBackground,
                      foregroundColor: AppTheme.primaryGreen,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
    );
  }

  Widget _buildStatItem({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Column(
      children: [
        Icon(icon, color: Colors.white, size: 20),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.9),
            fontSize: 11,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildCacheList() {
    if (_basemaps.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const IconTile(
              icon: Icons.storage_outlined,
              color: AppTheme.primaryGreen,
              size: 80,
            ),
            const SizedBox(height: 16),
            Text(
              'No Basemaps Found',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppTheme.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Add basemaps to see cache information',
              style: TextStyle(
                fontSize: 14,
                color: AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: EdgeInsets.fromLTRB(
          16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      itemCount: _basemaps.length,
      itemBuilder: (context, index) {
        final basemap = _basemaps[index];
        final cacheInfo = _cacheInfoMap[basemap.id];
        
        return _buildCacheItem(basemap, cacheInfo);
      },
    );
  }

  Widget _buildCacheItem(Basemap basemap, CacheInfo? cacheInfo) {
    final sizeInBytes = cacheInfo?.sizeInBytes ?? 0;
    final tileCount = cacheInfo?.tileCount ?? 0;
    final isPdf = basemap.isPdfBasemap;
    final hasCache = sizeInBytes > 0;
    
    // Warna lencana tipe dari palet app.
    Color typeColor;
    IconData typeIcon;
    String typeLabel;

    if (basemap.type == BasemapType.builtin) {
      typeColor = AppTheme.primaryBlue;
      typeIcon = Icons.public;
      typeLabel = 'BUILTIN';
    } else if (isPdf) {
      typeColor = AppTheme.errorColor;
      typeIcon = Icons.picture_as_pdf;
      typeLabel = 'PDF';
    } else {
      typeColor = AppTheme.primaryGreen;
      typeIcon = Icons.map;
      typeLabel = 'TMS';
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TemplateCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconTile(icon: typeIcon, color: typeColor, size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        basemap.name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      StatusPill(label: typeLabel, color: typeColor),
                    ],
                  ),
                ),
                if (hasCache)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    color: AppTheme.errorColor,
                    onPressed: () => _clearCache(basemap),
                    tooltip: 'Clear Cache',
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.inputBackground,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _buildInfoRow(
                                Icons.storage_rounded,
                                'Storage',
                                _formatSize(sizeInBytes),
                              ),
                            ),
                            Container(
                              width: 1,
                              height: 30,
                              color: AppTheme.borderColor,
                            ),
                            Expanded(
                              child: _buildInfoRow(
                                Icons.grid_on,
                                'Tiles',
                                tileCount.toString(),
                              ),
                            ),
                          ],
                        ),
                        if (cacheInfo?.lastModified != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            height: 1,
                            color: AppTheme.borderColor,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(
                                Icons.access_time,
                                size: 16,
                                color: AppTheme.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Last modified: ${_formatDate(cacheInfo!.lastModified!)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (isPdf) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.warningColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Colors.orange[800],
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Sharp-zoom tiles made from the PDF. Clearing them frees '
                        'space; they are rendered again from the PDF when needed.',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.orange[800],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (!isPdf && !hasCache) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppTheme.inputBackground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: AppTheme.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'No cache yet. Cache will be created when you use this basemap.',
                        style: TextStyle(
                          fontSize: 11,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 18, color: AppTheme.textSecondary),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                color: AppTheme.textSecondary,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1F2937),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year} ${date.hour}:${date.minute.toString().padLeft(2, '0')}';
  }
}

class CacheInfo {
  final int sizeInBytes;
  final int tileCount;
  final DateTime? lastModified;
  final bool isShared;

  CacheInfo({
    required this.sizeInBytes,
    required this.tileCount,
    this.lastModified,
    this.isShared = false,
  });
}
