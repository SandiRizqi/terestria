import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'dart:io';
import '../../models/settings/app_settings.dart';
import '../../services/background/background_tracking_service.dart';
import '../../services/settings_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/backup/backup_actions.dart';
import '../../widgets/common/template_parts.dart';
import '../../widgets/settings/diagnostic_log_section.dart';
import '../ar/camera_view_setup.dart';
import 'ar_core_notice.dart';
import 'gps_settings_screen.dart';
import '../../widgets/common/modal_parts.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final SettingsService _settingsService = SettingsService();
  late AppSettings _settings;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    await _settingsService.initialize();
    setState(() {
      _settings = _settingsService.settings;
      _isLoading = false;
    });
  }

  Future<void> _showColorPicker({
    required String title,
    required Color currentColor,
    required Function(Color) onColorChanged,
  }) async {
    Color pickerColor = currentColor;

    await showDialog(
      context: context,
      builder: (context) => AppAlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: pickerColor,
            onColorChanged: (color) => pickerColor = color,
            pickerAreaHeightPercent: 0.8,
            enableAlpha: false,
            displayThumbColor: true,
            paletteType: PaletteType.hsvWithHue,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () {
              onColorChanged(pickerColor);
              Navigator.pop(context);
            },
            child: const Text('Select'),
          ),
        ],
      ),
    );
  }

  Future<void> _showResetDialog() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Reset Settings'),
        content: const Text('Are you sure you want to reset all settings to default values?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.errorColor,
            ),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _settingsService.resetToDefaults();
      setState(() => _settings = _settingsService.settings);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Settings reset to defaults')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(context, title: 'Settings'),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBackground,
      appBar: templateAppBar(
        context,
        title: 'Settings',
        actions: [
          TileIconButton(
            icon: Icons.restore_rounded,
            tooltip: 'Reset to Defaults',
            onPressed: _showResetDialog,
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: ContentWidth(child: SafeArea(
        bottom: false,
        child: ListView(
          padding: EdgeInsets.only(bottom: 24 + MediaQuery.paddingOf(context).bottom),
          children: [
            _buildHeader(),

            // Appearance Section
            _buildSectionTitle('Appearance'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildDarkModeTile(),
            ),

            const SizedBox(height: 24),

            // Photo Section
            _buildSectionTitle('Photo'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildPhotoWatermarkTile(),
            ),

            const SizedBox(height: 24),

            // Data Collection Section
            _buildSectionTitle('Data Collection'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _buildSliderTile(
                    title: 'Max Concurrent Tracking',
                    subtitle:
                        'How many projects can track at the same time (${_settings.maxConcurrentTracking})',
                    value: _settings.maxConcurrentTracking.toDouble(),
                    min: AppSettings.minConcurrentTracking.toDouble(),
                    max: AppSettings.maxConcurrentTrackingLimit.toDouble(),
                    divisions: AppSettings.maxConcurrentTrackingLimit -
                        AppSettings.minConcurrentTracking,
                    onChanged: (value) async {
                      await _settingsService
                          .updateMaxConcurrentTracking(value.round());
                      setState(() => _settings = _settingsService.settings);
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  _buildToggleTile(
                    icon: Icons.light_mode_rounded,
                    color: AppTheme.warningText,
                    title: 'Keep screen on while tracking',
                    subtitle: _settings.keepScreenOnWhileTracking
                        ? 'Screen stays on while Terestria is open (uses more battery)'
                        : 'Screen turns off normally; tracking continues',
                    value: _settings.keepScreenOnWhileTracking,
                    onChanged: (v) async {
                      await _settingsService.updateKeepScreenOnWhileTracking(v);
                      // Berlaku langsung bila tracking sedang berjalan.
                      await BackgroundTrackingService()
                          .applyScreenWakePreference();
                    },
                  ),
                  const Divider(height: 1, indent: 56),
                  _buildToggleTile(
                    icon: Icons.cloud_sync_rounded,
                    color: AppTheme.infoText,
                    title: 'Auto-sync when online',
                    subtitle: _settings.autoSyncWhenOnline
                        ? 'Pending records upload automatically when a connection is available'
                        : 'Upload manually with the Sync button',
                    value: _settings.autoSyncWhenOnline,
                    onChanged: (v) =>
                        _settingsService.updateAutoSyncWhenOnline(v),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Measurement Units Section
            _buildSectionTitle('Measurement Units'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _buildAreaUnitTile(),
                  const Divider(height: 1, indent: 56),
                  _buildLengthUnitTile(),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Map Colors Section
            _buildSectionTitle('Map Colors'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _buildColorTile(
                    title: 'Point Color',
                    subtitle: 'Color for point markers',
                    color: _settings.pointColor,
                    onTap: () => _showColorPicker(
                      title: 'Select Point Color',
                      currentColor: _settings.pointColor,
                      onColorChanged: (color) async {
                        await _settingsService.updatePointColor(color);
                        setState(() => _settings = _settingsService.settings);
                      },
                    ),
                  ),
                  const Divider(height: 1, indent: 72),
                  _buildColorTile(
                    title: 'Line Color',
                    subtitle: 'Color for line features',
                    color: _settings.lineColor,
                    onTap: () => _showColorPicker(
                      title: 'Select Line Color',
                      currentColor: _settings.lineColor,
                      onColorChanged: (color) async {
                        await _settingsService.updateLineColor(color);
                        setState(() => _settings = _settingsService.settings);
                      },
                    ),
                  ),
                  const Divider(height: 1, indent: 72),
                  _buildColorTile(
                    title: 'Polygon Color',
                    subtitle: 'Color for polygon features',
                    color: _settings.polygonColor,
                    onTap: () => _showColorPicker(
                      title: 'Select Polygon Color',
                      currentColor: _settings.polygonColor,
                      onColorChanged: (color) async {
                        await _settingsService.updatePolygonColor(color);
                        setState(() => _settings = _settingsService.settings);
                      },
                    ),
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Map Appearance Section
            _buildSectionTitle('Map Appearance'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  _buildSliderTile(
                    title: 'Point Size',
                    subtitle: 'Size of point markers (${_settings.pointSize.toStringAsFixed(0)} px)',
                    value: _settings.pointSize,
                    min: 8.0,
                    max: 24.0,
                    divisions: 16,
                    onChanged: (value) async {
                      await _settingsService.updatePointSize(value);
                      setState(() => _settings = _settingsService.settings);
                    },
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _buildSliderTile(
                    title: 'Line Width',
                    subtitle: 'Width of line features (${_settings.lineWidth.toStringAsFixed(1)} px)',
                    value: _settings.lineWidth,
                    min: 1.0,
                    max: 10.0,
                    divisions: 18,
                    onChanged: (value) async {
                      await _settingsService.updateLineWidth(value);
                      setState(() => _settings = _settingsService.settings);
                    },
                  ),
                  const Divider(height: 1, indent: 16, endIndent: 16),
                  _buildSliderTile(
                    title: 'Polygon Opacity',
                    subtitle: 'Transparency of polygon fill (${(_settings.polygonOpacity * 100).toStringAsFixed(0)}%)',
                    value: _settings.polygonOpacity,
                    min: 0.1,
                    max: 1.0,
                    divisions: 9,
                    onChanged: (value) async {
                      await _settingsService.updatePolygonOpacity(value);
                      setState(() => _settings = _settingsService.settings);
                    },
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // PDF Settings Section
            _buildSectionTitle('PDF Processing'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: _buildPdfDpiTile(),
            ),

            const SizedBox(height: 24),

            // GPS / Location Section
            _buildSectionTitle('Location'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: ListTile(
                leading: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryGreen.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(Icons.gps_fixed,
                      color: AppTheme.primaryText, size: 20),
                ),
                title: const Text('GPS & Location Accuracy',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: const Text(
                    'Accuracy filter, smoothing, static-noise, speed',
                    style: TextStyle(fontSize: 12)),
                trailing: Icon(Icons.arrow_forward_ios_rounded,
                    size: 16, color: AppTheme.textSecondary),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const GpsSettingsScreen()),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Cadangan data lokal (ZIP) — sama dengan opsi di dialog logout.
            _buildSectionTitle('Data'),
            TemplateGroupCard(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              child: Builder(
                // Context tile sendiri → share sheet berasal dari tile ini.
                builder: (tileContext) => ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGreen.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(Icons.archive_outlined,
                        color: AppTheme.primaryText, size: 20),
                  ),
                  title: const Text('Back up data to a file',
                      style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: const Text(
                      'Projects, records, unsent photos and unsaved tracks '
                      'as one ZIP (GeoJSON inside)',
                      style: TextStyle(fontSize: 12)),
                  trailing: Icon(Icons.ios_share_rounded,
                      size: 18, color: AppTheme.textSecondary),
                  onTap: () => createAndShareBackup(tileContext),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Log diagnostik: Mode Diagnostik, bagikan & hapus log
            _buildSectionTitle('Diagnostic Logs'),
            const DiagnosticLogSection(),

            const SizedBox(height: 32),

            // Wajib tampil di app yang memakai ARCore; iPhone memakai ARKit.
            if (Platform.isAndroid) ...[
              _buildSectionTitle('Camera view'),
              const TemplateGroupCard(
                margin: EdgeInsets.symmetric(horizontal: 16),
                child: Column(children: [
                  CameraViewSetupRow(),
                  Divider(height: 1, indent: 16, endIndent: 16),
                  ArCoreNotice(),
                ]),
              ),
              const SizedBox(height: 24),
            ],

            // Preview Card
            _buildSectionTitle('Preview'),
            _buildPreviewCard(),
          ],
        ),
      )),
    );
  }

  /// Kalimat pengantar (dulu banner hijau "App Preferences").
  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Text(
        'Customize units, colors, and appearance',
        style: TextStyle(color: AppTheme.textSecondary, fontSize: 14),
      ),
    );
  }

  Widget _buildSectionTitle(String title) => TemplateSectionLabel(title);

  /// Tema: ikut HP, terang, atau gelap (tasks/spec-locimap-port.md P3; dulu saklar Dark Mode).
  Widget _buildDarkModeTile() {
    final mode = _settings.themeMode;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primaryGreen.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(Icons.dark_mode_rounded, color: AppTheme.primaryText, size: 20),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Theme', style: TextStyle(fontWeight: FontWeight.w600)),
                Text(
                  switch (mode) {
                    ThemeMode.system => 'Follows the phone setting',
                    ThemeMode.dark => 'Dark theme on',
                    ThemeMode.light => 'Light theme on',
                  },
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<ThemeMode>(
              style: SegmentedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.brightness_auto_rounded, size: 18),
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('System', maxLines: 1, softWrap: false))),
                ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_rounded, size: 18),
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Light', maxLines: 1, softWrap: false))),
                ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_rounded, size: 18),
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text('Dark', maxLines: 1, softWrap: false))),
              ],
              selected: {mode},
              onSelectionChanged: (selection) async {
                await _settingsService.updateThemeMode(selection.first);
                if (mounted) setState(() => _settings = _settingsService.settings);
              },
            ),
          ),
        ],
      ),
    );
  }


  Widget _buildToggleTile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required bool value,
    required Future<void> Function(bool) onChanged,
  }) {
    return SwitchListTile(
      secondary: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      value: value,
      activeColor: AppTheme.primaryColor,
      onChanged: (v) async {
        await onChanged(v);
        if (mounted) setState(() => _settings = _settingsService.settings);
      },
    );
  }

  Widget _buildPhotoWatermarkTile() {
    return SwitchListTile(
      secondary: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.primaryGreen.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.branding_watermark_rounded,
            color: AppTheme.primaryText, size: 20),
      ),
      title: const Text('Photo watermark',
          style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(_settings.photoWatermark
          ? 'Photos are stamped with the logo + GPS/time info'
          : 'Photos are saved as taken (smaller files)'),
      value: _settings.photoWatermark,
      activeColor: AppTheme.primaryColor,
      onChanged: (value) async {
        await _settingsService.updatePhotoWatermark(value);
        setState(() => _settings = _settingsService.settings);
      },
    );
  }

  Widget _buildAreaUnitTile() {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.primaryGreen.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.crop_square, color: AppTheme.primaryText, size: 20),
      ),
      title: const Text('Area Unit', style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(_settings.areaUnit.name),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textSecondary),
      onTap: () => _showAreaUnitDialog(),
    );
  }

  Widget _buildLengthUnitTile() {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: AppTheme.primaryGreen.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(Icons.straighten, color: AppTheme.primaryText, size: 20),
      ),
      title: const Text('Length Unit', style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(_settings.lengthUnit.name),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textSecondary),
      onTap: () => _showLengthUnitDialog(),
    );
  }

  Future<void> _showAreaUnitDialog() async {
    final selected = await showDialog<AreaUnit>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Select Area Unit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: AreaUnit.values.map((unit) {
            return RadioListTile<AreaUnit>(
              title: Text(unit.name),
              subtitle: Text(unit.symbol),
              value: unit,
              groupValue: _settings.areaUnit,
              onChanged: (value) => Navigator.pop(context, value),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null) {
      await _settingsService.updateAreaUnit(selected);
      setState(() => _settings = _settingsService.settings);
    }
  }

  Future<void> _showLengthUnitDialog() async {
    final selected = await showDialog<LengthUnit>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Select Length Unit'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: LengthUnit.values.map((unit) {
            return RadioListTile<LengthUnit>(
              title: Text(unit.name),
              subtitle: Text(unit.symbol),
              value: unit,
              groupValue: _settings.lengthUnit,
              onChanged: (value) => Navigator.pop(context, value),
            );
          }).toList(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null) {
      await _settingsService.updateLengthUnit(selected);
      setState(() => _settings = _settingsService.settings);
    }
  }

  Widget _buildColorTile({
    required String title,
    required String subtitle,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ListTile(
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: AppTheme.borderColor, width: 3),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 4,
              offset: const Offset(0, 2),
            ),
          ],
        ),
      ),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textSecondary),
      onTap: onTap,
    );
  }

  Widget _buildSliderTile({
    required String title,
    required String subtitle,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required Function(double) onChanged,
  }) {
    return Column(
      children: [
        ListTile(
          title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            label: value.toStringAsFixed(1),
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildPdfDpiTile() {
    return ListTile(
      leading: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.deepOrange.withOpacity(0.1),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.picture_as_pdf_rounded, color: Colors.deepOrange, size: 20),
      ),
      title: const Text('PDF DPI', style: TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('${_settings.pdfDpi} DPI - ${_getDpiDescription()}'),
      trailing: Icon(Icons.arrow_forward_ios_rounded, size: 16, color: AppTheme.textSecondary),
      onTap: () => _showPdfDpiDialog(),
    );
  }

  String _getDpiDescription() {
    if (_settings.pdfDpi <= 150) return 'Fast, Low quality';
    if (_settings.pdfDpi <= 200) return 'Balanced';
    if (_settings.pdfDpi <= 300) return 'High quality';
    return 'Very high quality, slower';
  }

  Future<void> _showPdfDpiDialog() async {
    final dpiOptions = Platform.isIOS 
        ? [150, 200, 250] // iOS: lebih konservatif
        : [150, 200, 250, 300]; // Android: bisa lebih tinggi

    final selected = await showDialog<int>(
      context: context,
      builder: (context) => AppAlertDialog(
        title: const Text('Select PDF DPI'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (Platform.isIOS)
              Container(
                padding: const EdgeInsets.all(12),
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: AppTheme.warningColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppTheme.warningColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: AppTheme.warningText, size: 20),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'iOS: Higher DPI may cause memory issues',
                        style: TextStyle(fontSize: 12, color: AppTheme.warningText),
                      ),
                    ),
                  ],
                ),
              ),
            ...dpiOptions.map((dpi) {
              String description;
              if (dpi <= 150) description = 'Fast, Low quality';
              else if (dpi <= 200) description = 'Balanced (Recommended)';
              else if (dpi <= 250) description = 'High quality';
              else description = 'Very high quality, slower';

              return RadioListTile<int>(
                title: Text('$dpi DPI'),
                subtitle: Text(description),
                value: dpi,
                groupValue: _settings.pdfDpi,
                onChanged: (value) => Navigator.pop(context, value),
              );
            }).toList(),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (selected != null) {
      await _settingsService.updatePdfDpi(selected);
      setState(() => _settings = _settingsService.settings);
    }
  }

  Widget _buildPreviewCard() {
    return TemplateGroupCard(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Visual Settings Preview',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
            ),
          ),
          const SizedBox(height: 16),
          
          // Point preview
          Row(
            children: [
              Container(
                width: _settings.pointSize * 2,
                height: _settings.pointSize * 2,
                decoration: BoxDecoration(
                  color: _settings.pointColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.3),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              const Text('Point Marker'),
            ],
          ),
          const SizedBox(height: 16),
          
          // Line preview
          Row(
            children: [
              Container(
                width: 60,
                height: _settings.lineWidth,
                decoration: BoxDecoration(
                  color: _settings.lineColor,
                  borderRadius: BorderRadius.circular(_settings.lineWidth / 2),
                ),
              ),
              const SizedBox(width: 16),
              const Text('Line Feature'),
            ],
          ),
          const SizedBox(height: 16),
          
          // Polygon preview
          Row(
            children: [
              Container(
                width: 60,
                height: 40,
                decoration: BoxDecoration(
                  color: _settings.polygonColor.withOpacity(_settings.polygonOpacity),
                  border: Border.all(color: _settings.polygonColor, width: 2),
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              const SizedBox(width: 16),
              const Text('Polygon Feature'),
            ],
          ),
          
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 8),
          
          // Measurement examples
          Text(
            'Area: ${_settings.formatArea(10000)}',
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            'Distance: ${_settings.formatDistance(1500)}',
            style: const TextStyle(fontSize: 14),
          ),
        ],
      ),
    );
  }
}
