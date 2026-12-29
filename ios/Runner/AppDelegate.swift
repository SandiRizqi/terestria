import Flutter
import UIKit
import Firebase

@main
@objc class AppDelegate: FlutterAppDelegate {
  // Render tile basemap PDF (tasks/spec-pdf-tiles.md); hidup selama app.
  private let pdfTiles = PdfTilesPlugin()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    FirebaseApp.configure()
    
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }
    
    GeneratedPluginRegistrant.register(with: self)
    // Camera view (tasks/spec-ar-view.md (LociMap))
    if let registrar = self.registrar(forPlugin: "ArViewPlugin") {
      ArViewPlugin.register(with: registrar)
    }
    registerDeviceHealthChannel()
    if let controller = window?.rootViewController as? FlutterViewController {
      pdfTiles.register(messenger: controller.binaryMessenger)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // Free storage for field readiness checks (Dart: DeviceHealthService).
  // Battery-optimization methods are Android-only and return "not implemented".
  private func registerDeviceHealthChannel() {
    guard let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "io.github.sandirizqi.terestria/device_health",
      binaryMessenger: controller.binaryMessenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "getFreeDiskBytes":
        let url = URL(fileURLWithPath: NSHomeDirectory())
        if let values = try? url.resourceValues(
             forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
          result(NSNumber(value: capacity))
        } else {
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }
  
  // Handle notification when app is in foreground
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([[.alert, .sound, .badge]])
  }
  
  // Handle notification tap
  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    completionHandler()
  }
}
