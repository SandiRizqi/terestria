import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/basemap_model.dart';
import '../../services/basemap/pdf_overlay.dart';
import '../../theme/app_theme.dart';
import 'reload_on_reconnect.dart';

const String _osm = '© OpenStreetMap contributors';

/// Teks atribusi peta yang sedang tampil. [roads]: jalan OSM sedang dipakai.
/// Null bila basemap buatan user tidak punya atribusi.
String? mapAttributionText(Basemap? basemap, {bool roads = false}) {
  // PDF overlay digambar di atas OSM (lihat buildBasemapLayers).
  final base =
      basemap == null || isPdfOverlayBasemap(basemap) ? _osm : (basemap.attribution?.trim() ?? '');
  if (!roads || base.contains('OpenStreetMap')) return base.isEmpty ? null : base;
  return base.isEmpty ? _osm : '$base, $_osm';
}

/// Atribusi sumber peta, wajib menurut lisensi OpenStreetMap dan penyedia tile lain. Letakkan di
/// `Stack` peta, di atas panel bawah. Data OSM: ketuk untuk membuka halaman hak ciptanya.
class MapAttribution extends StatelessWidget {
  final Basemap? basemap;
  final bool roads;
  final double bottom;
  final double left;

  /// Default: tidak masuk ke bawah tombol peta di kanan.
  final double right;

  /// Pembuka URL; test menggantinya supaya tidak membuka browser.
  final Future<bool> Function(Uri uri) openUrl;

  const MapAttribution(
      {super.key,
      required this.basemap,
      this.roads = false,
      this.bottom = 4,
      this.left = 4,
      this.right = 76,
      this.openUrl = _openInBrowser});

  static Future<bool> _openInBrowser(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false; // HP tanpa browser: atribusinya sendiri tetap terbaca.
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = mapAttributionText(basemap, roads: roads);
    final osm = text?.contains('OpenStreetMap') ?? false;
    // Peta PDF tersimpan di HP; peta lain butuh sinyal untuk area yang belum pernah dibuka.
    final online = basemap?.type != BasemapType.pdf;
    return Positioned(
      left: left,
      bottom: bottom,
      right: right,
      child: Align(
        alignment: Alignment.bottomLeft,
        heightFactor: 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (online) const OfflineMapNotice(),
            if (text != null)
              Semantics(
                link: osm,
                child: GestureDetector(
                  onTap: osm
                      ? () => openUrl(Uri.parse('https://www.openstreetmap.org/copyright'))
                      : null,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: AppTheme.cardBackground.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(text,
                        style: TextStyle(fontSize: 11, height: 1.2, color: AppTheme.textPrimary)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
