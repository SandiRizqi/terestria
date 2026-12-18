import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../services/location_service_v2.dart';
import '../../services/tracking/tracking_notification.dart';
import '../../services/tracking/tracking_session.dart';
import '../../services/tracking/tracking_session_manager.dart';
import '../../models/geo_data_model.dart';
import '../../theme/app_theme.dart';
import '../../widgets/collection/gps_status_banners.dart';
import '../../widgets/common/template_parts.dart';
import 'dart:async';
import 'dart:io' show Platform;

import 'gnss_status_screen.dart';
import '../../services/gps/ntrip_caster.dart';
import '../../services/gps/ntrip_probe.dart';
import '../../services/gps/raw_gnss_service.dart';
import '../../widgets/gnss/phone_rtk_settings_card.dart';
import '../../widgets/gnss/phone_rtk_switch.dart';

import '../../utils/app_logger.dart';
import '../../utils/ui_feedback.dart';
class LocationProviderScreen extends StatefulWidget {
  const LocationProviderScreen({Key? key}) : super(key: key);

  @override
  State<LocationProviderScreen> createState() => _LocationProviderScreenState();
}

class _LocationProviderScreenState extends State<LocationProviderScreen> {
  final LocationServiceV2 _locationService = LocationServiceV2();
  final TextEditingController _hostController =
      TextEditingController(text: '192.168.42.1');
  final TextEditingController _portController =
      TextEditingController(text: '9090');

  LocationProvider _selectedProvider = LocationProvider.phone;
  CoordinateFormat _coordinateFormat = CoordinateFormat.llh;
  FixQuality _requiredFixQuality = FixQuality.any;

  bool _isConnecting = false;
  bool _isConnected = false;
  EmlidStatus _emlidState = const EmlidStatus();
  bool _isTesting = false;
  bool _isReceivingData = false; // NEW: track if data is being received
  DateTime? _lastDataReceived; // NEW: timestamp of last data
  String _consoleLog = '';
  GeoPoint? _currentLocation;
  String? _fixStatus;
  String? _satelliteCount;
  StreamSubscription<GeoPoint>? _locationSubscription;
  StreamSubscription<String>? _consoleSubscription;
  final _phoneRtkKey = GlobalKey<PhoneRtkSettingsCardState>();
  final _casterStore = NtripCasterStore();
  ({double lat, double lon})? _roughPosition;

  @override
  void initState() {
    super.initState();
    _listenToConsoleUpdates();
    _locationService.emlidStatus.addListener(_onEmlidStatus);
    _emlidState = _locationService.emlidStatus.value;
    _loadSavedSettings();
  }

  /// Status koneksi dari service (termasuk sambung-ulang otomatis di
  /// background) — layar tak lagi menebak status sendiri.
  void _onEmlidStatus() {
    if (!mounted) return;
    final st = _locationService.emlidStatus.value;
    setState(() {
      _emlidState = st;
      _isConnected = st.connected;
      if (!st.connected) _isReceivingData = false;
    });
  }

  /// Posisi kasar untuk jarak mountpoint Phone RTK (tanpa menunggu).
  /// Tes koneksi memakai akun yang sama dengan mesin RTK; caster bisa menolak
  /// koneksi kedua, jadi mesin dijeda selama tes.
  Future<NtripProbeResult> _probeWithRtkPaused({
    required String host,
    required int port,
    required String user,
    required String password,
    required String mountpoint,
    required double lat,
    required double lon,
  }) =>
      _locationService.phoneRtk.whilePaused(() => probeMountpoint(
          host: host,
          port: port,
          user: user,
          password: password,
          mountpoint: mountpoint,
          lat: lat,
          lon: lon));

  void _loadRoughPosition() {
    if (_roughPosition != null || !Platform.isAndroid) return;
    _locationService.getCurrentLocation().then((p) {
      if (p != null && mounted) {
        setState(() => _roughPosition = (lat: p.latitude, lon: p.longitude));
      }
    }).catchError((_) {});
  }

  Future<void> _loadSavedSettings() async {
    // Load saved location settings
    await _locationService.loadLocationSettings();
    if (_locationService.currentProvider == LocationProvider.rawGnss) {
      await _locationService.phoneRtk.loadEnabled();
      _loadRoughPosition();
    }

    // Load Emlid connection settings
    final savedEmlidSettings =
        await _locationService.loadEmlidConnectionSettings();

    // Update UI with loaded settings
    if (mounted) {
      setState(() {
        _selectedProvider = _locationService.currentProvider;
        _requiredFixQuality = _locationService.currentFixQuality;

        // Update Emlid connection fields if saved
        if (savedEmlidSettings['host'] != null) {
          _hostController.text = savedEmlidSettings['host']!;
        }
        if (savedEmlidSettings['port'] != null) {
          _portController.text = savedEmlidSettings['port']!;
        }
        if (savedEmlidSettings['format'] != null) {
          final formatIndex = int.tryParse(savedEmlidSettings['format']!);
          if (formatIndex != null &&
              formatIndex < CoordinateFormat.values.length) {
            _coordinateFormat = CoordinateFormat.values[formatIndex];
          }
        }

        // Check if Emlid is already connected
        _isConnected = _locationService.isEmlidConnected;
        _isReceivingData = _locationService.isEmlidStreaming;
        _lastDataReceived = _locationService.lastEmlidDataTime;
      });

      logDebug(
          'DEBUG UI: Loaded provider=${_selectedProvider.name}, fix=${_requiredFixQuality.name}', tag: 'GPS');
      logDebug(
          'DEBUG UI: Emlid settings - host=${_hostController.text}, port=${_portController.text}, format=${_coordinateFormat.name}', tag: 'GPS');
      logDebug(
          'DEBUG UI: Emlid connected=${_isConnected}, streaming=${_isReceivingData}', tag: 'GPS');

      // Auto-reconnect if Emlid was selected but not connected
      if (_selectedProvider == LocationProvider.emlid &&
          !_isConnected &&
          savedEmlidSettings['host'] != null &&
          savedEmlidSettings['port'] != null) {
        logDebug('DEBUG UI: Auto-reconnecting to Emlid...', tag: 'GPS');
        _showSuccess('Auto-reconnecting to Emlid GPS...');
        await _connectToEmlid();
      }
    }
  }

  @override
  void dispose() {
    _locationService.emlidStatus.removeListener(_onEmlidStatus);
    _locationSubscription?.cancel();
    _consoleSubscription?.cancel();
    _hostController.dispose();
    _portController.dispose();
    // DON'T disconnect Emlid here - keep connection alive for data collection
    // Only disconnect when user explicitly disconnects or changes provider
    super.dispose();
  }

  void _listenToConsoleUpdates() {
    _consoleSubscription = _locationService.consoleStream.listen((log) {
      if (mounted) {
        setState(() {
          _consoleLog += '$log\n';

          // Track if we're receiving data
          if (log.contains('< ') || log.contains('Valid position')) {
            _isReceivingData = true;
            _lastDataReceived = DateTime.now();
          }

          // Keep only last 2000 characters
          if (_consoleLog.length > 2000) {
            _consoleLog = _consoleLog.substring(_consoleLog.length - 2000);
          }
        });
      }
    });

    // Check periodically if data has stopped coming
    Timer.periodic(const Duration(seconds: 5), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_isConnected && _lastDataReceived != null) {
        final timeSinceLastData = DateTime.now().difference(_lastDataReceived!);
        if (timeSinceLastData.inSeconds > 10) {
          setState(() {
            _isReceivingData = false;
          });
        }
      }
    });
  }

  Future<void> _connectToEmlid() async {
    if (_hostController.text.isEmpty || _portController.text.isEmpty) {
      _showError('Please enter host and port');
      return;
    }

    setState(() {
      _isConnecting = true;
      _consoleLog = '';
    });

    try {
      final host = _hostController.text.trim();
      final portText = _portController.text.trim();
      final port = int.tryParse(portText);

      logDebug(
          'DEBUG: Attempting to connect to $host:$portText (parsed as $port)', tag: 'GPS');

      if (port == null || port < 1 || port > 65535) {
        throw Exception('Invalid port number: $portText');
      }

      final success = await _locationService.connectEmlidTCP(
        host: host,
        port: port,
        coordinateFormat: _coordinateFormat,
      );

      if (mounted) {
        setState(() {
          _isConnected = success;
          _isConnecting = false;
        });

        if (success) {
          _showSuccess('Connected to Emlid GPS');
        } else {
          _showError('Failed to connect to Emlid GPS');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isConnecting = false;
          _isConnected = false;
        });
        _showError(loggedErrorMessage('Could not connect to the receiver', e, tag: 'EMLID'));
      }
    }
  }

  Future<void> _disconnectFromEmlid() async {
    await _locationService.disconnectEmlidTCP();
    if (mounted) {
      setState(() {
        _isConnected = false;
        _isReceivingData = false;
        _lastDataReceived = null;
        _consoleLog = '';
        _currentLocation = null;
        _fixStatus = null;
        _satelliteCount = null;
      });
      _showSuccess('Disconnected from RTK GPS');
    }
  }

  Future<void> _testConnection() async {
    if (_selectedProvider == LocationProvider.emlid && !_isConnected) {
      _showError('Please connect to RTK GPS first');
      return;
    }

    setState(() {
      _isTesting = true;
      _currentLocation = null;
      _fixStatus = null;
      _satelliteCount = null;
    });

    try {
      _locationSubscription?.cancel();

      if (_selectedProvider == LocationProvider.phone) {
        // ✅ Prominent Disclosure: hanya tampilkan jika izin belum diberikan
        final status = await Permission.locationWhenInUse.status;
        if (!status.isGranted) {
          final agreed = await _showLocationPermissionRationale();
          if (!agreed) {
            setState(() => _isTesting = false);
            return;
          }
        }
        // Test phone GPS
        final location = await _locationService.getCurrentLocation();
        if (location != null && mounted) {
          setState(() {
            _currentLocation = location;
            _fixStatus = 'GPS';
            _isTesting = false;
          });
          _showSuccess('Phone GPS working correctly');
        } else {
          throw Exception('Failed to get phone GPS location');
        }
      } else if (_selectedProvider == LocationProvider.rawGnss) {
        // Phone RTK: mesin baru jalan setelah Save — jangan tes jalur Emlid.
        final rtk = _locationService.phoneRtk;
        if (!rtk.isRunning ||
            _locationService.currentProvider != LocationProvider.rawGnss) {
          setState(() => _isTesting = false);
          _showError('Phone RTK is not running yet. Tap Save to start it, '
              'then test again.');
          return;
        }
        _locationSubscription = rtk.points.listen((location) {
          if (!mounted) return;
          setState(() {
            _currentLocation = location;
            _fixStatus = location.fixQuality;
            _satelliteCount = location.satelliteCount?.toString();
            _isTesting = false;
          });
        });
        await Future.delayed(const Duration(seconds: 5));
        if (mounted && _currentLocation == null) {
          setState(() => _isTesting = false);
          _showError('No Phone RTK position yet. Stand under open sky and '
              'wait a minute, then test again.');
        }
      } else {
        // Test Emlid GPS - get continuous stream
        _locationSubscription = _locationService.trackEmlidLocation().listen(
          (location) {
            if (mounted) {
              setState(() {
                _currentLocation = location;
                _fixStatus = location.fixQuality;
                _satelliteCount = location.satelliteCount?.toString();
                _isTesting = false;
              });
            }
          },
          onError: (error) {
            if (mounted) {
              setState(() {
                _isTesting = false;
              });
              _showError(loggedErrorMessage('GPS test failed', error, tag: 'GPS'));
            }
          },
        );

        // Wait a bit to receive data
        await Future.delayed(const Duration(seconds: 3));

        if (mounted && _currentLocation == null) {
          setState(() {
            _isTesting = false;
          });
          _showError('No data received from RTK GPS');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isTesting = false;
        });
        _showError(loggedErrorMessage('Test failed', e, tag: 'GPS'));
      }
    }
  }

  Future<void> _saveSettings() async {
    // Stop testing stream if active
    _locationSubscription?.cancel();

    // Sesi multi-project terikat sumber GPS saat Start. Ganti provider saat
    // ada sesi merekam dari sumber lama → sesi itu berhenti menerima titik.
    // Phone RTK: HP tanpa raw GNSS / carrier phase ditolak dengan alasan.
    if (_selectedProvider == LocationProvider.rawGnss) {
      final card = _phoneRtkKey.currentState;
      if (card?.hasPendingAccount == true) {
        _showError('Tap "Sign in" to check the NTRIP account first, or clear '
            'the password field.');
        return;
      }
      // lastCheck dinilai ulang dengan minimum satelit di GPS settings.
      var check = RawGnssService.instance.lastCheck ?? card?.check;
      if (check == null) {
        _showSuccess('Checking this phone for Phone RTK (about 15 s)…');
        try {
          check = await RawGnssService.instance.checkEligibility();
        } on RawGnssException catch (e) {
          _showError(e.message);
          return;
        }
        if (!mounted) return;
      }
      // Belum ada satelit (menyiapkan di dalam ruangan): boleh disimpan, GPS HP
      // dipakai sampai RTK memberi posisi.
      if (!check.eligibility.eligible && !check.eligibility.inconclusive) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Phone RTK is not available'),
            content: Text(check!.eligibility.message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
        return;
      }
      try {
        await card?.save();
      } catch (e) {
        _showError(loggedErrorMessage('Could not save the caster', e, tag: 'GPS'));
        return;
      }
      if (!mounted) return;
    }

    final newSource = switch (_selectedProvider) {
      LocationProvider.emlid => TrackSource.emlid,
      LocationProvider.rawGnss => TrackSource.rawGnss,
      LocationProvider.phone => TrackSource.phone,
    };
    final warning = providerSwitchWarningText(
        TrackingSessionManager.instance.recordingOnOtherSource(newSource));
    if (warning != null) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Switch GPS provider?'),
          content: Text(warning),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Switch'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    try {
      await _locationService.setLocationProvider(
        provider: _selectedProvider,
        requiredFixQuality: _requiredFixQuality,
      );

      if (mounted) {
        _showSuccess('Location provider settings saved');
        // 🔧 Return true to notify caller that settings changed
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        _showError(loggedErrorMessage('Could not save the settings', e, tag: 'GPS'));
      }
    }
  }

  // ✅ GOOGLE PLAY REQUIRED: Prominent Disclosure sebelum minta izin lokasi
  Widget _buildChecklistItem(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.check_circle_outline, size: 16, color: AppTheme.infoText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Future<bool> _showLocationPermissionRationale() async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Icon(Icons.location_on, color: AppTheme.infoText, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Location access',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primaryBlue.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.primaryBlue.withValues(alpha: 0.3)),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'What this permission is used for:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Finding the phone\'s GPS position to collect field survey data.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Data collected:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 6),
              _buildChecklistItem('GPS coordinates (latitude & longitude)'),
              _buildChecklistItem('Only while the app is in use'),
              _buildChecklistItem('Stored on this phone, not sent to any other server'),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.inputBackground,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.borderColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'How to revoke it at any time:',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Settings → Apps → Terestria → Permissions → Location → Don\'t allow',
                      style: TextStyle(fontSize: 12, color: AppTheme.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          ElevatedButton.icon(
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Allow'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.infoFill,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(context, true),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.errorFill,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _showSuccess(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: AppTheme.successFill,
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showCommonIPs() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Common Emlid IPs'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Select a common IP or enter manually:',
              style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 16),
            _buildIPOption('192.168.42.1', 'Emlid Hotspot (default)'),
            _buildIPOption('192.168.1.1', 'Router default'),
            const Divider(height: 24),
            Text(
              'Tip: Check your WiFi settings to find the router/gateway IP',
              style: TextStyle(
                  fontSize: 11,
                  color: AppTheme.warningText,
                  fontStyle: FontStyle.italic),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('CANCEL'),
          ),
        ],
      ),
    );
  }

  Widget _buildIPOption(String ip, String description) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () {
          setState(() {
            _hostController.text = ip;
          });
          Navigator.pop(context);
          _showSuccess('IP set to $ip');
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Icon(Icons.router, size: 20, color: AppTheme.infoText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      ip,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppTheme.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  bool _checkFixQuality() {
    final q = _currentLocation?.fixQuality;
    return q != null &&
        meetsFixRequirement(_requiredFixQuality, q,
            accuracy: _currentLocation?.accuracy);
  }

  Color _getFixQualityColor() {
    if (_currentLocation?.fixQuality == null) return Colors.grey;

    switch (_currentLocation!.fixQuality?.toLowerCase()) {
      case 'fix':
        return AppTheme.successText;
      case 'float':
        return AppTheme.warningText;
      case 'autonomous':
        return AppTheme.infoText;
      default:
        return Colors.grey;
    }
  }

  Widget _buildEmlidNotice({
    required Color color,
    required IconData icon,
    required String title,
    required String detail,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color, width: 2),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                        color: color.withOpacity(0.9))),
                const SizedBox(height: 4),
                Text(detail, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        backgroundColor: AppTheme.scaffoldBackground,
        appBar: templateAppBar(
          context,
          title: 'Location Provider',
          actions: [
            TileIconButton(
              icon: Icons.save_outlined,
              onPressed: _saveSettings,
              tooltip: 'Save Settings',
            ),
            const SizedBox(width: 16),
          ],
        ),
        body: ContentWidth(child: SafeArea(
          top: true,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Provider Selection
                _buildSectionTitle('Location Source', Icons.satellite_alt),
                const SizedBox(height: 12),
                _buildProviderCard(
                  provider: LocationProvider.phone,
                  icon: Icons.smartphone,
                  title: 'Phone GPS',
                  subtitle: 'Use built-in phone GPS',
                ),
                const SizedBox(height: 12),
                _buildProviderCard(
                  provider: LocationProvider.emlid,
                  icon: Icons.router,
                  title: 'RTK GPS',
                  subtitle: 'Connect via TCP/IP network',
                ),
                if (Platform.isAndroid) ...[
                  const SizedBox(height: 12),
                  _buildProviderCard(
                    provider: LocationProvider.rawGnss,
                    icon: Icons.settings_input_antenna,
                    title: 'Phone RTK',
                    subtitle: 'Phone raw GNSS + NTRIP corrections (InaCORS)',
                  ),
                ],
                if (_selectedProvider == LocationProvider.rawGnss) ...[
                  const SizedBox(height: 16),
                  // Sebelum disimpan sebagai provider, Save yang menyalakan.
                  if (_locationService.currentProvider ==
                      LocationProvider.rawGnss) ...[
                    PhoneRtkSwitch(
                      enabled: _locationService.phoneRtk.enabled,
                      status: _locationService.phoneRtk.status,
                      isCapturing: () => _locationService.phoneRtk.capturing,
                      recordingSessions: () => TrackingSessionManager.instance
                          .recordingFrom(TrackSource.rawGnss),
                      onChanged: _locationService.setPhoneRtkOn,
                    ),
                    PhoneRtkBanners(
                      status: _locationService.phoneRtk.status,
                      requiredQuality: _locationService.currentFixQuality,
                    ),
                    const SizedBox(height: 12),
                  ],
                  PhoneRtkSettingsCard(
                    key: _phoneRtkKey,
                    store: _casterStore,
                    onCheck: () => RawGnssService.instance.checkEligibility(),
                    initialCheck: RawGnssService.instance.lastCheck,
                    position: _roughPosition,
                    probe: _probeWithRtkPaused,
                    onAccountChanged: (signedIn) => _locationService
                        .ntripAccountChanged(signedIn: signedIn),
                  ),
                ],
                // Satelit, sinyal & kemampuan HP (Phone RTK, SPEC.md §3.1b)
                if (Platform.isAndroid) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => const GnssStatusScreen())),
                    icon: const Icon(Icons.satellite_alt_outlined),
                    label: const Text('GNSS Status'),
                  ),
                ],

                // Emlid Connection Settings
                if (_selectedProvider == LocationProvider.emlid) ...[
                  const SizedBox(height: 24),
                  _buildSectionTitle(
                      'Emlid Connection', Icons.settings_ethernet),
                  const SizedBox(height: 8),
                  // Helper text
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppTheme.warningColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lightbulb_outline,
                            size: 18, color: AppTheme.warningText),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tip: Make sure your phone is connected to the RTK WiFi. '
                            'Check the  IP in ReachView app or WiFi settings.',
                            style: TextStyle(
                                fontSize: 12, color: AppTheme.textPrimary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TemplateGroupCard(
                    padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          // IP Address field
                          TextField(
                            controller: _hostController,
                            decoration: InputDecoration(
                              labelText: 'Host/IP Address',
                              hintText: '192.168.42.1',
                              prefixIcon: const Icon(Icons.dns),
                              border: const OutlineInputBorder(),
                              helperText: 'Emlid hotspot usually: 192.168.42.1',
                              helperMaxLines: 1,
                              helperStyle: const TextStyle(fontSize: 11),
                              suffixIcon: !_isConnected
                                  ? IconButton(
                                      icon: const Icon(Icons.refresh, size: 20),
                                      tooltip: 'Use common IPs',
                                      onPressed: () {
                                        _showCommonIPs();
                                      },
                                    )
                                  : null,
                            ),
                            keyboardType: TextInputType.text,
                            inputFormatters: [
                              FilteringTextInputFormatter.allow(
                                  RegExp(r'[0-9.]')),
                            ],
                            enabled: !_isConnected,
                          ),
                          const SizedBox(height: 16),
                          // Port field
                          TextField(
                            controller: _portController,
                            decoration: const InputDecoration(
                              labelText: 'Port',
                              hintText: '9090',
                              prefixIcon: Icon(Icons.numbers),
                              border: OutlineInputBorder(),
                              helperText: 'Common ports: 9090, 5000',
                              helperMaxLines: 1,
                              helperStyle: TextStyle(fontSize: 11),
                            ),
                            keyboardType: const TextInputType.numberWithOptions(
                                signed: false, decimal: false),
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(5),
                            ],
                            enabled: !_isConnected,
                          ),
                          const SizedBox(height: 16),
                          DropdownButtonFormField<CoordinateFormat>(
                            isExpanded: true,
                            value: _coordinateFormat,
                            decoration: const InputDecoration(
                              labelText: 'Data Format',
                              prefixIcon: Icon(Icons.code),
                              border: OutlineInputBorder(),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: CoordinateFormat.nmea,
                                child: Text('NMEA (Standard GPS)'),
                              ),
                              DropdownMenuItem(
                                value: CoordinateFormat.llh,
                                child: Text('LLH (Lat/Lon/Height)'),
                              ),
                              DropdownMenuItem(
                                value: CoordinateFormat.xyz,
                                child: Text('XYZ (ECEF Coordinates)'),
                              ),
                            ],
                            onChanged: _isConnected
                                ? null
                                : (value) {
                                    if (value != null) {
                                      setState(() {
                                        _coordinateFormat = value;
                                      });
                                    }
                                  },
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _isConnecting
                                      ? null
                                      : ((_isConnected ||
                                              _emlidState.reconnecting)
                                          ? _disconnectFromEmlid
                                          : _connectToEmlid),
                                  icon: _isConnecting
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(
                                              strokeWidth: 2),
                                        )
                                      : Icon((_isConnected ||
                                              _emlidState.reconnecting)
                                          ? Icons.close
                                          : Icons.link),
                                  label: Text(_isConnecting
                                      ? 'Connecting...'
                                      : ((_isConnected ||
                                              _emlidState.reconnecting)
                                          ? 'Disconnect'
                                          : 'Connect')),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: (_isConnected ||
                                            _emlidState.reconnecting)
                                        ? AppTheme.errorColor
                                        : AppTheme.primaryGreen,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(48),
                                    shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(14)),
                                  ),
                                ),
                              ),
                            ],
                          ),

                          // Connection Status Indicators
                          if (_isConnected) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: _isReceivingData
                                    ? AppTheme.successColor.withOpacity(0.1)
                                    : AppTheme.warningColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _isReceivingData
                                      ? AppTheme.successText
                                      : AppTheme.warningText,
                                  width: 2,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    _isReceivingData
                                        ? Icons.check_circle
                                        : Icons.warning,
                                    color: _isReceivingData
                                        ? AppTheme.successText
                                        : AppTheme.warningText,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          _isReceivingData
                                              ? 'Data Streaming'
                                              : 'Connected but No Data',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: _isReceivingData
                                                ? AppTheme.successText
                                                : AppTheme.warningText,
                                          ),
                                        ),
                                        if (_lastDataReceived != null) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            'Last data: ${_formatTimeSince(_lastDataReceived!)}',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: AppTheme.textSecondary,
                                            ),
                                          ),
                                        ],
                                        if (!_isReceivingData) ...[
                                          const SizedBox(height: 4),
                                          const Text(
                                            'Check: Position Output enabled in ReachView?',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontStyle: FontStyle.italic,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (!_isConnected && _emlidState.reconnecting) ...[
                            const SizedBox(height: 12),
                            _buildEmlidNotice(
                              color: AppTheme.warningText,
                              icon: Icons.sync,
                              title: 'Connection lost. Reconnecting'
                                  '${_emlidState.reconnectAttempt > 0 ? ' (attempt ${_emlidState.reconnectAttempt})' : ''}…',
                              detail: "Stay within the receiver's Wi-Fi "
                                  'range. Tap Disconnect to stop.',
                            ),
                          ],
                          if (_isConnected && _emlidState.belowRequirement) ...[
                            const SizedBox(height: 12),
                            _buildEmlidNotice(
                              color: AppTheme.errorText,
                              icon: Icons.gps_not_fixed,
                              title: 'RTK ${(_emlidState.lastQuality ?? 'unknown').toUpperCase()}'
                                  ', below the required '
                                  '${_emlidState.requiredQuality.toUpperCase()}',
                              detail: 'Positions are shown but NOT recorded '
                                  'until the fix quality improves.',
                            ),
                          ],
                          const SizedBox(height: 8),
                          // Connection info
                          if (_hostController.text.isNotEmpty &&
                              _portController.text.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryBlue.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: AppTheme.primaryBlue.withOpacity(0.3)),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.info_outline,
                                      size: 16, color: AppTheme.infoText),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Will connect to ${_hostController.text.trim()}:${_portController.text.trim()}',
                                      style: TextStyle(
                                          fontSize: 12, color: AppTheme.infoText),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    
                  ),

                  // Console Log
                  if (_consoleLog.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Card(
                      color: AppTheme.textPrimary,
                      child: Container(
                        padding: const EdgeInsets.all(12.0),
                        height: 150,
                        child: SingleChildScrollView(
                          reverse: true,
                          child: Text(
                            _consoleLog,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              color: Colors.greenAccent,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],

                // Fix Quality Settings
                const SizedBox(height: 24),
                _buildSectionTitle('Position Quality', Icons.verified),
                const SizedBox(height: 12),
                TemplateGroupCard(
                  padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Required Fix Quality:',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<FixQuality>(
                          isExpanded: true,
                          value: _requiredFixQuality,
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.gps_fixed),
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: FixQuality.corrected,
                              child: Text('Corrected: DGPS/Float within 2 m, or Fix'),
                            ),
                            DropdownMenuItem(
                              value: FixQuality.any,
                              child: Text('Any (Accept all positions)'),
                            ),
                            DropdownMenuItem(
                              value: FixQuality.autonomous,
                              child: Text('Autonomous or better'),
                            ),
                            DropdownMenuItem(
                              value: FixQuality.float,
                              child: Text('Float or better (~dm on an RTK receiver)'),
                            ),
                            DropdownMenuItem(
                              value: FixQuality.fix,
                              child: Text('Fixed only (~cm accuracy)'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              setState(() {
                                _requiredFixQuality = value;
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.info_outline,
                                  size: 18, color: AppTheme.infoText),
                              SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Points will only be recorded when fix quality meets this requirement',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  
                ),

                // Test Connection
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _isTesting ? null : _testConnection,
                  icon: _isTesting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow),
                  label: Text(_isTesting ? 'Testing...' : 'Test Connection',
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),

                // Location Data Display
                if (_currentLocation != null) ...[
                  const SizedBox(height: 24),
                  _buildSectionTitle('Current Position', Icons.location_on),
                  const SizedBox(height: 12),
                  TemplateGroupCard(
                    padding: const EdgeInsets.all(16.0),
                      child: Column(
                        children: [
                          // Fix Status
                          if (_fixStatus != null) ...[
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                const Row(
                                  children: [
                                    Icon(Icons.gps_fixed, size: 18),
                                    SizedBox(width: 8),
                                    Text('Fix Quality:',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold)),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _getFixQualityColor(),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _fixStatus!.toUpperCase(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 24),
                          ],

                          // Coordinates
                          _buildDataRow('Latitude',
                              '${_currentLocation!.latitude.toStringAsFixed(8)}°'),
                          const SizedBox(height: 8),
                          _buildDataRow('Longitude',
                              '${_currentLocation!.longitude.toStringAsFixed(8)}°'),

                          if (_currentLocation!.altitude != null) ...[
                            const SizedBox(height: 8),
                            _buildDataRow('Altitude',
                                '${_currentLocation!.altitude!.toStringAsFixed(2)} m'),
                          ],

                          if (_currentLocation!.accuracy != null) ...[
                            const SizedBox(height: 8),
                            _buildDataRow('Accuracy',
                                '±${_currentLocation!.accuracy!.toStringAsFixed(2)} m'),
                          ],

                          if (_satelliteCount != null) ...[
                            const SizedBox(height: 8),
                            _buildDataRow('Satellites', _satelliteCount!),
                          ],

                          // Quality Check
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: _checkFixQuality()
                                  ? AppTheme.successColor.withOpacity(0.1)
                                  : AppTheme.warningColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _checkFixQuality()
                                    ? AppTheme.successText
                                    : AppTheme.warningText,
                                width: 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  _checkFixQuality()
                                      ? Icons.check_circle
                                      : Icons.warning,
                                  color: _checkFixQuality()
                                      ? AppTheme.successText
                                      : AppTheme.warningText,
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _checkFixQuality()
                                        ? 'Position meets quality requirements'
                                        : 'Position quality below requirements',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      color: _checkFixQuality()
                                          ? AppTheme.successText
                                          : AppTheme.warningText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    
                  ),
                ],

                const SizedBox(height: 32),
              ],
            ),
          ),
        )));
  }

  /// Judul bagian kapital abu (gaya template); [icon] tidak lagi ditampilkan.
  Widget _buildSectionTitle(String title, IconData icon) =>
      TemplateSectionLabel(title, padding: const EdgeInsets.only(left: 4));

  Widget _buildProviderCard({
    required LocationProvider provider,
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final isSelected = _selectedProvider == provider;

    return TemplateCard(
      selected: isSelected,
      onTap: () async {
        setState(() {
          if (_selectedProvider != provider) {
            _requiredFixQuality =
                qualityForProvider(provider, _requiredFixQuality);
          }
          _selectedProvider = provider;
        });
        if (provider == LocationProvider.rawGnss) _loadRoughPosition();
        // Reset connection if switching away from Emlid
        if (provider != LocationProvider.emlid && _isConnected) {
          await _disconnectFromEmlid();
        }
      },
      child: Row(
        children: [
          IconTile(
            icon: icon,
            color: isSelected ? AppTheme.primaryGreen : AppTheme.textSecondary,
            filled: isSelected,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (isSelected)
            Icon(
              Icons.check_circle,
              color: AppTheme.primaryText,
              size: 24,
            ),
        ],
      ),
    );
  }

  Widget _buildDataRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppTheme.textSecondary,
            fontSize: 13,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
      ],
    );
  }

  String _formatTimeSince(DateTime time) {
    final duration = DateTime.now().difference(time);
    if (duration.inSeconds < 60) {
      return '${duration.inSeconds}s ago';
    } else if (duration.inMinutes < 60) {
      return '${duration.inMinutes}m ago';
    } else {
      return '${duration.inHours}h ago';
    }
  }
}
