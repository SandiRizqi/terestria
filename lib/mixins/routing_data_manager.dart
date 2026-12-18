import 'dart:io' show Platform;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/basemap/road_geometry_index.dart';
import '../services/basemap/road_tile_provider.dart';
import '../services/routing_service.dart';
import '../theme/app_theme.dart';

/// Mixin bersama untuk manajemen data routing OSM (import .pbf, hapus, dan
/// **tarik data jalan dari server per company**) + picker road tersimpan
/// offline. Dipakai oleh navigation & notification map agar keduanya identik:
/// perubahan/penambahan di sini otomatis ikut di kedua layar.
///
/// Host menyediakan lima kait: [routingService], [osmFilePath] (get/set),
/// [initRoutingEngine], dan [showRoutingSnack]. State [isImportingOsm] dimiliki
/// mixin dan boleh dibaca host untuk menampilkan overlay loading.
mixin RoutingDataManager<T extends StatefulWidget> on State<T> {
  // ─── Kait yang disediakan host ─────────────────────────────────────────────
  RoutingService get routingService;
  String? get osmFilePath;
  set osmFilePath(String? value);

  /// Bangun/rebuild engine routing (host mem-forward ke _initRouter miliknya).
  Future<void> initRoutingEngine({bool reinit = false});

  /// Tampilkan pesan singkat (host mem-forward ke snackbar miliknya).
  void showRoutingSnack(String message);

  // ─── State milik mixin ─────────────────────────────────────────────────────
  bool isImportingOsm = false;

  // ─── Basemap jaringan jalan (Opsi B: raster on-device, lazy + cache) ────────
  /// Provider tile jalan untuk data aktif; `null` = belum ada data / index kosong.
  RoadTileProvider? roadTileProvider;

  /// Toggle tampil layer jalan (default HIDUP; dipersist per perangkat).
  bool roadLayerOn = true;

  static const String _roadLayerPrefKey = 'road_layer_visible';

  /// Muat status toggle tersimpan lalu bangun provider dari data aktif.
  /// Panggil sekali saat initState layar peta.
  Future<void> loadRoadLayerState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      roadLayerOn = prefs.getBool(_roadLayerPrefKey) ?? true;
    } catch (_) {}
    await refreshRoadLayer();
  }

  /// Nyala/mati layer jalan + persist. Aman dipanggil dari tombol toolbar.
  Future<void> toggleRoadLayer() async {
    roadLayerOn = !roadLayerOn;
    if (mounted) setState(() {});
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_roadLayerPrefKey, roadLayerOn);
    } catch (_) {}
  }

  /// Bangun ulang [roadTileProvider] dari `.pbf` aktif (di isolate). Dipanggil
  /// saat data jalan berganti (import/download/activate) atau dihapus.
  /// Decoupled dari routing engine → jalan tetap tampil walau routing mati (iOS).
  Future<void> refreshRoadLayer() async {
    final path = osmFilePath;
    if (path == null) {
      if (mounted) setState(() => roadTileProvider = null);
      return;
    }
    try {
      final saved = await routingService.listDownloadedRoads();
      final companyId = RoutingService.companyIdForPath(path, saved);
      final index = await buildRoadIndexFromFile(path);
      if (!mounted) return;
      setState(() {
        roadTileProvider = index.isEmpty
            ? null
            : RoadTileProvider(
                index: index,
                basemapId: RoutingService.roadBasemapId(companyId),
              );
      });
    } catch (_) {
      if (mounted) setState(() => roadTileProvider = null);
    }
  }

  // ─── Ketersediaan routing per-platform ─────────────────────────────────────

  /// Android = GraphHopper native; iOS = mesin routing Dart offline (bila
  /// [RoutingService.iosEngineEnabled]). Bila iOS engine dimatikan → fitur
  /// dinonaktifkan dgn dialog jelas, peta/GPS/kompas/ukur/collect tetap normal.
  bool get isRoutingAvailable => routingAvailable(
        isAndroid: Platform.isAndroid,
        isIos: Platform.isIOS,
        iosEngineEnabled: RoutingService.iosEngineEnabled,
      );

  /// Dialog informatif saat user mencoba fitur routing di platform yang belum
  /// didukung (iOS). Dipakai bersama oleh semua entry-point routing.
  void showRoutingUnavailableDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        title: Row(children: [
          Icon(Icons.directions_off_rounded, color: AppTheme.warningText),
          SizedBox(width: 8),
          Expanded(child: Text('Navigation not available yet')),
        ]),
        content: const Text(
          'Offline routing & navigation are currently available on Android '
          'only.\n\nEverything else works normally on this device: map, GPS, '
          'compass, measuring tools and data collection.',
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(context),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.white,
            ),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  // ─── Import / delete file .pbf manual ──────────────────────────────────────

  Future<void> importOsmFile() async {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }
    final result = await FilePicker.platform.pickFiles(
      type: FileType.any,
      dialogTitle: 'Select routing file (.pbf / .osm)',
    );
    if (result == null || result.files.isEmpty) return;
    final path = result.files.first.path;
    if (path == null) return;

    final ext = path.split('.').last.toLowerCase();
    if (ext != 'pbf' && ext != 'osm') {
      showRoutingSnack('⚠️ Invalid file. Please select a .pbf or .osm file');
      return;
    }

    setState(() => isImportingOsm = true);
    final imported = await routingService.importOsmFile(path);
    if (!mounted) return;
    setState(() {
      isImportingOsm = false;
      osmFilePath = imported;
    });

    if (imported != null) {
      showRoutingSnack('✅ Routing data imported. Building routing engine...');
      initRoutingEngine(reinit: true);
      await refreshRoadLayer(); // data jalan berganti → bangun ulang basemap
    } else {
      showRoutingSnack('❌ Failed to import routing file');
    }
  }

  Future<void> deleteOsmFile() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Routing Data?'),
        content: const Text(
            'Routing data will be removed. You will need to re-import to use navigation.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await routingService.deleteOsmFile();
    if (mounted) setState(() => osmFilePath = null);
    await refreshRoadLayer(); // data dihapus → matikan basemap jalan
    showRoutingSnack('🗑️ Routing data deleted');
  }

  // ─── Dialog / bottom sheet ─────────────────────────────────────────────────

  void showOsmMissingDialog() {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Row(children: [
          Icon(Icons.warning_rounded, color: AppTheme.warningText),
          SizedBox(width: 8),
          Text('Routing Data Missing'),
        ]),
        content: const Text(
          'Navigation needs road data.\n\n'
          'Download it directly from the server (per company), or import a .pbf file manually.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Later'),
          ),
          TextButton.icon(
            onPressed: () {
              Navigator.pop(context);
              showSavedRoadsPicker();
            },
            icon: const Icon(Icons.folder_open_rounded, size: 16),
            label: const Text('Saved'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              downloadRoadsFromServer();
            },
            icon: const Icon(Icons.cloud_download_rounded, size: 16),
            label: const Text('Download'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> showOsmManagementSheet() async {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }

    // Tentukan sumber data aktif SEBELUM membangun sheet: cocokkan file aktif
    // dengan daftar road cloud tersimpan. Cocok → cloud (punya company id+name
    // untuk Update); tidak cocok tapi ada file → file lokal (Replace/Delete).
    DownloadedRoad? activeCloud;
    if (osmFilePath != null) {
      final saved = await routingService.listDownloadedRoads();
      for (final d in saved) {
        if (d.path == osmFilePath) {
          activeCloud = d;
          break;
        }
      }
    }
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Routing Data',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Offline routing needs road data (.pbf).',
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 16),
              if (osmFilePath == null)
                ..._buildNoDataActions()
              else if (activeCloud != null)
                ..._buildCloudActiveActions(activeCloud)
              else
                ..._buildLocalActiveActions(),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }

  /// Kartu status data aktif (dipakai oleh state cloud & lokal).
  Widget _activeCard({
    required IconData icon,
    required Color color,
    required String label,
    required String detail,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: color)),
              Text(
                detail,
                style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ]),
    );
  }

  /// State A — belum ada data: Download / Saved / Import.
  List<Widget> _buildNoDataActions() {
    return [
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppTheme.warningColor.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.warningColor.withValues(alpha: 0.3)),
        ),
        child: Row(children: [
          Icon(Icons.warning_rounded, color: AppTheme.warningText, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'No road data yet. Download it from the server or import a .pbf file.',
              style: TextStyle(fontSize: 12, color: AppTheme.warningText),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            downloadRoadsFromServer();
          },
          icon: const Icon(Icons.cloud_download_rounded, size: 16),
          label: const Text('Download from Server'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            showSavedRoadsPicker();
          },
          icon: const Icon(Icons.folder_open_rounded, size: 16),
          label: const Text('Saved Roads (Offline)'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.primaryText,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            importOsmFile();
          },
          icon: const Icon(Icons.file_open_rounded, size: 16),
          label: const Text('Import .pbf File'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.textPrimary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
    ];
  }

  /// State B — aktif dari CLOUD: Update / Ganti / Hapus / Download PT lain.
  List<Widget> _buildCloudActiveActions(DownloadedRoad road) {
    return [
      _activeCard(
        icon: Icons.cloud_done_rounded,
        color: AppTheme.primaryGreen,
        label: 'Active (from server)',
        detail: road.name,
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            updateActiveCloudRoad(road);
          },
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: const Text('Update data'),
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primaryGreen,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              showSavedRoadsPicker();
            },
            icon: const Icon(Icons.swap_horiz_rounded, size: 16),
            label: const Text('Replace'),
            style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primaryText),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              _deleteCloudRoad(road);
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Delete'),
            style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorText),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            downloadRoadsFromServer();
          },
          icon: const Icon(Icons.cloud_download_rounded, size: 16),
          label: const Text('Download another company'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.textPrimary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
    ];
  }

  /// State C — aktif dari FILE LOKAL: Replace / Delete / beralih ke server.
  List<Widget> _buildLocalActiveActions() {
    return [
      _activeCard(
        icon: Icons.insert_drive_file_rounded,
        color: Colors.blueGrey,
        label: 'Local file',
        detail: osmFilePath!.split('/').last,
      ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              importOsmFile();
            },
            icon: const Icon(Icons.file_open_rounded, size: 16),
            label: const Text('Replace File'),
            style: OutlinedButton.styleFrom(
                foregroundColor: AppTheme.primaryText),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.pop(context);
              deleteOsmFile();
            },
            icon: const Icon(Icons.delete_outline_rounded, size: 16),
            label: const Text('Delete'),
            style: OutlinedButton.styleFrom(foregroundColor: AppTheme.errorText),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: () {
            Navigator.pop(context);
            downloadRoadsFromServer();
          },
          icon: const Icon(Icons.cloud_download_rounded, size: 16),
          label: const Text('Switch to server data'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppTheme.textPrimary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ),
    ];
  }

  // ─── Tarik data jalan dari server (TR_ROAD per company) ────────────────────

  /// Alur: pilih company (dari scope) → unduh .osm.pbf → pasang ke GraphHopper
  /// hingga siap route. Company tanpa data → dialog "belum tersedia".
  Future<void> downloadRoadsFromServer() async {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const Center(child: CircularProgressIndicator()),
    );
    final companies = await routingService.fetchDownloadableCompanies();
    if (!mounted) return;
    Navigator.pop(context);

    if (companies.isEmpty) {
      showRoutingSnack('⚠️ No company available for this account');
      return;
    }

    final downloaded =
        (await routingService.listDownloadedRoads()).map((d) => d.id).toSet();
    if (!mounted) return;
    final picked = await _showCompanyPicker(companies, downloaded);
    if (picked == null || !mounted) return;

    if (!picked.hasData) {
      _showRoadsUnavailableDialog();
      return;
    }

    await _downloadAndActivate(picked.id, picked.name);
  }

  /// Unduh + siapkan data jalan satu company lalu jadikan aktif. Dipakai oleh
  /// alur download (pilih company) maupun Update (company yang sudah aktif).
  Future<void> _downloadAndActivate(int companyId, String name,
      {String progressLabel = 'Downloading road data…'}) async {
    final status = ValueNotifier<String>(progressLabel);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(children: [
          const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (_, v, __) => Text(v),
            ),
          ),
        ]),
      ),
    );

    final result = await routingService.downloadAndPrepareRoads(
      companyId,
      name: name,
      onProgress: (m) => status.value = m,
    );
    if (mounted) Navigator.pop(context);
    status.dispose();
    if (!mounted) return;

    switch (result.status) {
      case RoadPrepareStatus.ready:
        final path = await routingService.getOsmFilePath();
        if (mounted) setState(() => osmFilePath = path);
        await refreshRoadLayer(); // data jalan baru → bangun ulang basemap
        showRoutingSnack('✅ ${result.message} ($name)');
        break;
      case RoadPrepareStatus.empty:
        _showRoadsUnavailableDialog();
        break;
      case RoadPrepareStatus.error:
        showRoutingSnack('❌ ${result.message}');
        break;
    }
  }

  /// Update data jalan yang sedang aktif (bersumber cloud): tarik ulang versi
  /// terbaru untuk company yang sama, tanpa memilih company lagi.
  Future<void> updateActiveCloudRoad(DownloadedRoad road) async {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }
    await _downloadAndActivate(road.id, road.name,
        progressLabel: 'Updating road data…');
  }

  /// Hapus satu data jalan cloud tersimpan; bila sedang aktif, kosongkan engine.
  Future<void> _deleteCloudRoad(DownloadedRoad road) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Delete Road Data?'),
        content: Text(
            'Road data "${road.name}" will be removed from this device. You '
            'can download it again from the server at any time.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.errorText),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await routingService.deleteDownloadedRoads(road.id);
    if (mounted && osmFilePath == road.path) {
      setState(() => osmFilePath = null);
      await refreshRoadLayer(); // data aktif dihapus → matikan basemap jalan
    }
    showRoutingSnack('🗑️ Road data deleted');
  }

  Future<DownloadableCompany?> _showCompanyPicker(
      List<DownloadableCompany> companies, Set<int> downloadedIds) {
    return showModalBottomSheet<DownloadableCompany>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Select Company',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
            const Divider(height: 1),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: companies.length,
                separatorBuilder: (_, __) =>
                    const Divider(height: 1, indent: 16),
                itemBuilder: (_, i) {
                  final c = companies[i];
                  final isSaved = downloadedIds.contains(c.id);
                  return ListTile(
                    leading: Icon(Icons.alt_route_rounded,
                        color: c.hasData ? AppTheme.primaryGreen : AppTheme.textSecondary),
                    title:
                        Text(c.name.isNotEmpty ? c.name : 'Company #${c.id}'),
                    subtitle: Text(c.hasData
                        ? '${c.roadCount} roads${isSaved ? ' • saved' : ''}'
                        : 'Not available'),
                    trailing: !c.hasData
                        ? Text('—', style: TextStyle(color: AppTheme.textSecondary))
                        : isSaved
                            ? const Chip(
                                label: Text('Update',
                                    style: TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                avatar: Icon(Icons.refresh_rounded, size: 14),
                              )
                            : const Icon(Icons.download_rounded, size: 20),
                    onTap: () => Navigator.pop(context, c),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _showRoadsUnavailableDialog() {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        title: Row(children: [
          Icon(Icons.info_outline_rounded, color: AppTheme.warningText),
          SizedBox(width: 8),
          Text('Not Available'),
        ]),
        content: const Text(
            'Road data for this company is not available on the server yet.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  /// Pilih road data yang sudah tersimpan lokal (OFFLINE, tanpa unduh ulang).
  Future<void> showSavedRoadsPicker() async {
    if (!isRoutingAvailable) { showRoutingUnavailableDialog(); return; }
    final saved = await routingService.listDownloadedRoads();
    if (!mounted) return;
    if (saved.isEmpty) {
      showRoutingSnack(
          'No saved road data yet. Download it from the server first.');
      return;
    }

    final chosen = await showModalBottomSheet<DownloadedRoad>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => StatefulBuilder(
        builder: (ctx, setSheet) {
          return SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Padding(
                  padding: EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Saved Roads (Offline)',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: saved.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, indent: 16),
                    itemBuilder: (_, i) {
                      final d = saved[i];
                      final isActive = osmFilePath == d.path;
                      return ListTile(
                        leading: Icon(Icons.map_rounded,
                            color:
                                isActive ? AppTheme.primaryGreen : AppTheme.textSecondary),
                        title: Text(d.name),
                        subtitle: isActive ? const Text('Currently active') : null,
                        trailing: IconButton(
                          icon: Icon(Icons.delete_outline_rounded,
                              color: AppTheme.errorText),
                          tooltip: 'Delete',
                          onPressed: () async {
                            await routingService.deleteDownloadedRoads(d.id);
                            saved.removeAt(i);
                            if (isActive && mounted) {
                              setState(() => osmFilePath = null);
                            }
                            setSheet(() {});
                            if (saved.isEmpty && ctx.mounted) Navigator.pop(ctx);
                          },
                        ),
                        onTap: () => Navigator.pop(ctx, d),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        },
      ),
    );
    if (chosen == null || !mounted) return;

    final status = ValueNotifier<String>('Building routing engine…');
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(children: [
          const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 16),
          Expanded(
            child: ValueListenableBuilder<String>(
              valueListenable: status,
              builder: (_, v, __) => Text(v),
            ),
          ),
        ]),
      ),
    );
    final result = await routingService.activateDownloadedRoads(
      chosen.id,
      onProgress: (m) => status.value = m,
    );
    if (mounted) Navigator.pop(context);
    status.dispose();
    if (!mounted) return;

    if (result.status == RoadPrepareStatus.ready) {
      final path = await routingService.getOsmFilePath();
      if (mounted) setState(() => osmFilePath = path);
      await refreshRoadLayer(); // aktifkan basemap jalan untuk data terpilih
      showRoutingSnack('✅ ${result.message} (${chosen.name})');
    } else {
      showRoutingSnack('❌ ${result.message}');
    }
  }
}
