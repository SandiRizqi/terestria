import 'package:flutter/material.dart';
import '../../models/basemap_model.dart';
import '../../services/basemap_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/template_parts.dart';
import 'basemap_management_screen.dart';

/// Bottom sheet untuk memilih basemap aktif (gaya template: kartu, yang aktif
/// bergaris hijau + "Active"). Dipakai layar koleksi data, navigasi, dan
/// peta notifikasi.
class BasemapSelectorSheet extends StatefulWidget {
  final Basemap? currentBasemap;
  final ValueChanged<Basemap> onBasemapSelected;

  const BasemapSelectorSheet({
    super.key,
    required this.currentBasemap,
    required this.onBasemapSelected,
  });

  @override
  State<BasemapSelectorSheet> createState() => _BasemapSelectorSheetState();
}

class _BasemapSelectorSheetState extends State<BasemapSelectorSheet> {
  final _basemapService = BasemapService();
  List<Basemap> _basemaps = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadBasemaps();
  }

  Future<void> _loadBasemaps() async {
    final basemaps = await _basemapService.getBasemaps();
    if (mounted) {
      setState(() {
        _basemaps = basemaps;
        _isLoading = false;
      });
    }
  }

  void _openManagement() {
    Navigator.pop(context);
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => const BasemapManagementScreen(),
      ),
    );
  }

  static String _typeLabel(Basemap basemap) => switch (basemap.type) {
        BasemapType.builtin => 'Built-in',
        BasemapType.pdf => 'PDF',
        BasemapType.custom => 'Custom TMS',
      };

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header ──────────────────────────────────────────────────────
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Choose basemap',
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.textPrimary,
                    ),
                  ),
                ),
                Material(
                  color: templateTileColor,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _openManagement,
                    borderRadius: BorderRadius.circular(14),
                    child: const Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.settings_rounded,
                              size: 18, color: AppTheme.textPrimary),
                          SizedBox(width: 6),
                          Text(
                            'Manage',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // ── List ────────────────────────────────────────────────────────
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_basemaps.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No basemaps yet.\nAdd one with the "Manage" button.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _basemaps.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final basemap = _basemaps[index];
                    final isSelected =
                        widget.currentBasemap?.id == basemap.id;
                    return TemplateCard(
                      selected: isSelected,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      onTap: () {
                        widget.onBasemapSelected(basemap);
                        Navigator.pop(context);
                      },
                      child: Row(
                        children: [
                          IconTile(
                            icon: basemap.type == BasemapType.pdf
                                ? Icons.picture_as_pdf_rounded
                                : Icons.map_rounded,
                            color: AppTheme.primaryGreen,
                            filled: isSelected,
                            size: 44,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  basemap.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.textPrimary,
                                  ),
                                ),
                                Text(
                                  _typeLabel(basemap),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (isSelected) ...[
                            const SizedBox(width: 8),
                            const StatusPill(
                              label: 'Active',
                              color: AppTheme.primaryGreen,
                              filled: true,
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
