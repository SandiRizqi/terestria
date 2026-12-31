import 'dart:async';
import 'dart:io' show Platform;
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:in_app_update/in_app_update.dart';
import 'screens/app/init_failure_screen.dart';
import 'screens/auth/splash_screen.dart';
import 'theme/app_theme.dart';
import 'services/gps/phone_rtk_controller.dart';
import 'services/firebase_messaging_service.dart';
import 'services/crashlytics_service.dart';
import 'services/location_service_v2.dart';
import "services/photo_migration_service.dart";
import 'services/update_service.dart';
import 'app_initializer.dart';
import 'services/settings_service.dart';
import 'services/logging/crashlytics_forwarder.dart';
import 'services/logging/log_setup.dart';
import 'services/tracking/tracking_engine.dart';
import 'utils/app_logger.dart';
import 'widgets/auth/session_expiry_listener.dart';
import 'services/tracking/tracking_persistence_coordinator.dart';
import 'utils/ios_container.dart';
import 'services/push_dispatcher.dart';

/// Koordinator persistensi sesi tracking (restore + flush ke SQLite). Disimpan
/// di top-level agar tetap hidup selama app berjalan.
TrackingPersistenceCoordinator? trackingPersistence;

void main() async {
  // Wrap everything in a guarded zone — last-resort catcher for async errors
  // that slip past FlutterError.onError and PlatformDispatcher.onError.
  await runZonedGuarded(
    () async {
      WidgetsFlutterBinding.ensureInitialized();

      // 0. Log berkas diagnostik (bisa dibagikan dari Settings) — paling awal
      //    agar kegagalan init berikutnya ikut tercatat.
      await initAppLogging(source: 'app');

      // Sebelum foto dan layer dibaca (lihat IosContainer).
      try {
        IosContainer.init((await getApplicationDocumentsDirectory()).path);
      } catch (e) {
        logWarn('App folder is unknown: $e', tag: 'APP');
      }

      // 1. Initialize Firebase FIRST (CRITICAL!)
      try {
        await Firebase.initializeApp();
        logDebug('✅ Firebase initialized successfully', tag: 'APP');

        // 2. Initialize Crashlytics (wires up all error handlers)
        await CrashlyticsService.instance.initialize();
        logDebug('✅ Crashlytics initialized', tag: 'APP');

        // 3. Register FCM background handler
        FirebaseMessaging.onBackgroundMessage(
            firebaseMessagingBackgroundHandler);
        logDebug('✅ Background message handler registered', tag: 'APP');

        _runPhotoMigration();
      } catch (e, stack) {
        logWarn('⚠️ Firebase initialization failed: $e', tag: 'APP');
        logWarn('⚠️ App will continue without Firebase features', tag: 'APP');
        // Crashlytics may not be ready yet, so just log locally
        logDebug(stack.toString(), tag: 'APP');
      }
      // Error tak tertangkap juga ke berkas log (handler Crashlytics tetap),
      // dan warn/error log menjadi breadcrumb Crashlytics.
      installErrorLogging();
      AppLogger.onWarnOrError = CrashlyticsLogForwarder(
        breadcrumb: crashlytics.addBreadcrumb,
        recordError: (e, s, reason) =>
            crashlytics.recordError(e, s, reason: reason),
      ).call;

      await _bootstrap();
    },
    // Zone-level catcher: records as fatal so it groups like a crash
    (error, stack) {
      // recordFatalError di bawah juga menulis ke berkas log (tag CRASH).
      crashlytics.recordFatalError(
        error,
        stack,
        reason: 'Uncaught zone error',
      );
    },
  );
}

/// Inisialisasi layanan app lalu tampilkan UI. Bila gagal (mis. database tak
/// bisa dibuka karena penyimpanan penuh) tampilkan layar pemulihan dengan
/// "Try again" & "Share diagnostic log" — dulu `runApp` tak pernah dipanggil
/// dan app macet di splash native.
Future<void> _bootstrap() async {
  // 4. Initialize app services (includes FCM if Firebase is ready)
  try {
    await AppInitializer().initialize();
  } catch (e, st) {
    logError('App initialization failed', tag: 'APP', error: e, stack: st);
    await AppLogger.flush();
    runApp(InitFailureApp(error: e, onRetry: _bootstrap));
    return;
  }

  // 5. Pulihkan sesi tracking multi-project dari SQLite + mulai persistensi,
  //    lalu pasang TrackingEngine: pemilik tunggal feed GPS (service +
  //    heartbeat) selama ada sesi merekam — bukan lagi layar collection.
  trackingPersistence = TrackingPersistenceCoordinator();
  try {
    await trackingPersistence!.restore();
  } catch (e, st) {
    logError('Tracking session restore failed', tag: 'APP', error: e, stack: st);
  }
  // Selalu pasang persistensi, walau restore gagal — tanpa ini sesi baru
  // tak pernah dicadangkan ke SQLite selama app berjalan.
  trackingPersistence!.attach();
  TrackingEngine.instance.attach();

  runApp(const TerestriaApp());
}

Future<void> _runPhotoMigration() async {
  final migrationService = PhotoMigrationService();

  if (!await migrationService.isMigrationCompleted()) {
    logDebug('🔄 Running photo migration...', tag: 'APP');
    final result =
        await migrationService.migratePhotosToPersistentStorage();
    if (result.hasErrors) {
      logWarn('⚠️ Migration had errors: ${result.summary}', tag: 'APP');
    } else {
      logDebug('✅ Migration completed: ${result.summary}', tag: 'APP');
    }
  }
}

class TerestriaApp extends StatefulWidget {
  const TerestriaApp({super.key});

  @override
  State<TerestriaApp> createState() => _TerestriaAppState();
}

class _TerestriaAppState extends State<TerestriaApp>
    with WidgetsBindingObserver {
  // Navigator key digunakan untuk mendapatkan context saat flexible update
  // selesai didownload, sehingga snackbar bisa ditampilkan dari mana saja.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    // Notifikasi tentang titik membuka layar lewat navigator ini.
    PushDispatcher.instance.navigatorKey = _navigatorKey;
    WidgetsBinding.instance
        .addPostFrameCallback((_) => PushDispatcher.instance.flushPending());
    // Token AppTheme dibaca saat build: ganti mode gelap = bangun ulang semua.
    AppTheme.darkMode.addListener(rebuildAllElements);
    WidgetsBinding.instance.addObserver(this);
    logDebug('✅ App lifecycle observer added', tag: 'APP');

    // Cek apakah ada flexible update yang sudah didownload saat app resume
    // (misal user menutup app saat download berlangsung, lalu buka lagi)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkFlexibleUpdateInstallStatus();
    });
  }

  /// Cek jika ada flexible update yang sudah selesai didownload
  /// dan belum diterapkan — tampilkan snackbar untuk ajak user restart.
  Future<void> _checkFlexibleUpdateInstallStatus() async {
    // In-app update hanya di Android (Google Play Core). iOS: lewati.
    if (!Platform.isAndroid) return;
    try {
      final info = await InAppUpdate.checkForUpdate()
          .timeout(const Duration(seconds: 8));

      if (info.installStatus == InstallStatus.downloaded) {
        logDebug('🔄 [Main] Flexible update sudah didownload, tampilkan snackbar', tag: 'APP');
        final ctx = _navigatorKey.currentContext;
        if (ctx != null && ctx.mounted) {
          UpdateService().showInstallSnackbar(ctx);
        }
      }
    } catch (e) {
      // Offline atau Play Store tidak tersedia → skip
      logWarn('⚠️ [Main] Install status check dilewati: $e', tag: 'APP');
    }
  }

  @override
  void dispose() {
    AppTheme.darkMode.removeListener(rebuildAllElements);
    WidgetsBinding.instance.removeObserver(this);
    logDebug('🗑️ App lifecycle observer removed', tag: 'APP');
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    // Tema "System" mengikuti HP (tasks/spec-locimap-port.md P3).
    SettingsService().onPlatformBrightnessChanged();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    logDebug('📱 [MAIN APP] Lifecycle changed to: $state', tag: 'APP');

    if (state == AppLifecycleState.paused) {
      PhoneRtkController.instance.onAppBackground();
      // App ke background: OS bisa membunuh proses kapan saja tanpa
      // `detached` → cadangkan titik sesi sekarang.
      trackingPersistence?.flushNow();
      AppLogger.flush();
    }

    if (state == AppLifecycleState.resumed) {
      PhoneRtkController.instance.onAppForeground();
    }

    if (state == AppLifecycleState.detached) {
      logWarn('⚠️ [MAIN APP] App is being killed - ensuring cleanup...', tag: 'APP');
      _ensureBackgroundTrackingStopped();
    }
  }

  Future<void> _ensureBackgroundTrackingStopped() async {
    try {
      // Simpan titik terakhir sesi ke SQLite dulu (dipulihkan sebagai paused
      // saat app dibuka lagi), lalu hentikan service (kebijakan: app di-kill →
      // GPS background berhenti, hemat baterai).
      await trackingPersistence?.flushNow();
      logInfo('App ditutup (detached)', tag: 'APP');
      await AppLogger.flush();
      if (TrackingEngine.instance.isActive) {
        logWarn('⚠️ [MAIN APP] Stopping active background tracking...', tag: 'APP');
        await LocationServiceV2().stopBackgroundTracking();
        await LocationServiceV2().stopGpsLog();
        logDebug('✅ [MAIN APP] Background tracking stopped', tag: 'APP');
      } else {
        logDebug('✅ [MAIN APP] No active tracking detected', tag: 'APP');
      }
    } catch (e, stack) {
      logError('❌ [MAIN APP] Error stopping background tracking: $e', tag: 'APP');
      crashlytics.recordError(
        e,
        stack,
        reason: 'Error stopping background tracking on app detach',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: SettingsService().themeModeNotifier,
      builder: (context, themeMode, _) {
        return MaterialApp(
          title: 'Terestria',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: themeMode,
          navigatorKey: _navigatorKey,
          // Dialog login ulang saat server menolak token (401) — data lokal
          // tetap utuh (logout akan menghapusnya).
          builder: (context, child) => SessionExpiryListener(
            navigatorKey: _navigatorKey,
            child: child ?? const SizedBox.shrink(),
          ),
          home: const SplashScreen(),
          // Navigator observer untuk breadcrumb screen transitions
          navigatorObservers: [CrashlyticsNavigatorObserver()],
        );
      },
    );
  }
}

/// Records screen navigation as Crashlytics breadcrumbs.
/// Helps trace which screen the user was on before a crash.
class CrashlyticsNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route route, Route? previousRoute) {
    final name = route.settings.name ?? route.runtimeType.toString();
    crashlytics.log('PUSH → $name');
  }

  @override
  void didPop(Route route, Route? previousRoute) {
    final prev = previousRoute?.settings.name ??
        previousRoute?.runtimeType.toString() ??
        'unknown';
    crashlytics.log('POP → $prev');
  }

  @override
  void didReplace({Route? newRoute, Route? oldRoute}) {
    final name = newRoute?.settings.name ??
        newRoute?.runtimeType.toString() ??
        'unknown';
    crashlytics.log('REPLACE → $name');
  }
}
