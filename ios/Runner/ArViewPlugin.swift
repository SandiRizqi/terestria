import ARKit
import Combine
import Flutter
import RealityKit
import UIKit

/// Kamera AR dengan objek peta (tasks/spec-ar-view.md (LociMap) §5). Kontrak SAMA dengan Android
/// `ArViewPlugin.kt`; klien Dart: `ar_platform.dart`. Kode ini hanya menggambar segitiga dan
/// melaporkan pose; rute, record, dan arah utara dihitung di Dart.
///
/// Channel: io.github.sandirizqi.terestria/ar
///   availability() → supported | unsupported
/// Per tampilan: io.github.sandirizqi.terestria/ar_view_<id>
///   setMeshes({meshes: [{positions, indices, color}]}), setTransform({yaw, x, y, z}), dispose()
/// Aliran: .../ar_view_<id>/frames
///   {tracking, issue, view, projection, planes: [tinggi, luas, ...], fps, restarted?}
final class ArViewPlugin: NSObject {
  static let channelName = "io.github.sandirizqi.terestria/ar"
  static let viewType = "io.github.sandirizqi.terestria/ar_view"

  private static var channel: FlutterMethodChannel?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "availability":
        result(isSupported ? "supported" : "unsupported")
      case "requestInstall":
        result(true)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
    registrar.register(ArViewFactory(messenger: registrar.messenger()), withId: viewType)
  }

  private static var isSupported: Bool {
    #if targetEnvironment(simulator)
    return false
    #else
    return ARWorldTrackingConfiguration.isSupported
    #endif
  }
}

final class ArViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    #if targetEnvironment(simulator)
    return EmptyArView(frame: frame)
    #else
    return ArSceneView(frame: frame, viewId: viewId, messenger: messenger)
    #endif
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

#if targetEnvironment(simulator)

/// RealityKit di simulator tidak punya sesi AR; tampilan kosong supaya app tetap bisa dibangun.
final class EmptyArView: NSObject, FlutterPlatformView {
  private let content: UIView

  init(frame: CGRect) {
    content = UIView(frame: frame)
    content.backgroundColor = .black
    super.init()
  }

  func view() -> UIView { return content }
}

#else

final class ArSceneView: NSObject, FlutterPlatformView, FlutterStreamHandler, ARSessionDelegate {
  private let arView: ARView
  private let root = AnchorEntity(world: SIMD3<Float>(0, 0, 0))
  private let methods: FlutterMethodChannel
  private let events: FlutterEventChannel
  private var sink: FlutterEventSink?
  private var updates: Cancellable?
  private var planes: [UUID: ARPlaneAnchor] = [:]
  private var lastError: FlutterError?

  /// Ruang AR berganti setelah interupsi; diberitahukan ke Dart di pembaruan berikutnya.
  private var restarted = false

  private var renderedFrames = 0
  private var fpsStart = CACurrentMediaTime()
  private var fps = 0.0

  init(frame: CGRect, viewId: Int64, messenger: FlutterBinaryMessenger) {
    arView = ARView(frame: frame, cameraMode: .ar, automaticallyConfigureSession: false)
    let name = "\(ArViewPlugin.viewType)_\(viewId)"
    methods = FlutterMethodChannel(name: name, binaryMessenger: messenger)
    events = FlutterEventChannel(name: "\(name)/frames", binaryMessenger: messenger)
    super.init()

    // Garis berwarna rata tidak membutuhkan efek ini; tanpanya HP lebih dingin.
    arView.renderOptions = [
      .disableMotionBlur, .disableDepthOfField, .disablePersonOcclusion, .disableGroundingShadows,
      .disableFaceMesh,
    ]
    arView.scene.addAnchor(root)
    updates = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] _ in
      self?.countFrame()
    }
    methods.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      self.handle(call, result: result)
    }
    events.setStreamHandler(self)
    arView.session.delegate = self
    run()
  }

  func view() -> UIView { return arView }

  private func run() {
    let configuration = ARWorldTrackingConfiguration()
    // Arah utara tidak diminta dari ARKit: penyelarasannya di Dart, sama untuk Android.
    configuration.worldAlignment = .gravity
    configuration.planeDetection = [.horizontal]
    configuration.environmentTexturing = .none
    arView.session.run(configuration)
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "setMeshes":
      do {
        try setMeshes(args["meshes"] as? [[String: Any]] ?? [])
        result(nil)
      } catch {
        result(FlutterError(code: "renderError", message: error.localizedDescription, details: nil))
      }
    case "setTransform":
      let value = { (key: String) -> Float in (args[key] as? NSNumber)?.floatValue ?? 0 }
      root.transform = Transform(
        scale: SIMD3<Float>(1, 1, 1),
        rotation: simd_quatf(angle: value("yaw"), axis: SIMD3<Float>(0, 1, 0)),
        translation: SIMD3<Float>(value("x"), value("y"), value("z")))
      result(nil)
    case "pause", "resume", "resize":
      // ARKit berhenti dan lanjut sendiri saat app ke latar; ukuran mengikuti UIView.
      result(nil)
    case "dispose":
      stop()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func stop() {
    updates?.cancel()
    updates = nil
    sink = nil
    arView.session.pause()
    arView.session.delegate = nil
    methods.setMethodCallHandler(nil)
    events.setStreamHandler(nil)
  }

  // MARK: Objek

  private func setMeshes(_ meshes: [[String: Any]]) throws {
    var entities: [ModelEntity] = []
    for mesh in meshes {
      guard let positionData = mesh["positions"] as? FlutterStandardTypedData,
        let indexData = mesh["indices"] as? FlutterStandardTypedData,
        let color = mesh["color"] as? NSNumber
      else { continue }
      let numbers = ArSceneView.floats(positionData.data)
      let indices = ArSceneView.ints(indexData.data)
      let count = numbers.count / 3
      if count == 0 || indices.isEmpty { continue }
      if indices.contains(where: { $0 < 0 || Int($0) >= count }) { continue }

      var descriptor = MeshDescriptor(name: "map")
      descriptor.positions = MeshBuffer(
        (0..<count).map { SIMD3<Float>(numbers[$0 * 3], numbers[$0 * 3 + 1], numbers[$0 * 3 + 2]) })
      descriptor.primitives = .triangles(indices.map { UInt32($0) })
      let resource = try MeshResource.generate(from: [descriptor])
      entities.append(ModelEntity(mesh: resource, materials: [ArSceneView.material(color.uint32Value)]))
    }
    root.children.removeAll()
    for entity in entities { root.addChild(entity) }
  }

  private static func material(_ argb: UInt32) -> UnlitMaterial {
    let part = { (shift: UInt32) -> CGFloat in CGFloat((argb >> shift) & 0xFF) / 255 }
    var material = UnlitMaterial()
    material.color = .init(tint: UIColor(red: part(16), green: part(8), blue: part(0), alpha: 1))
    // Warna penuh dibiarkan buram: RealityKit mengurutkan objek transparan per objek, jadi panah putih
    // bisa tertutup pita di bawahnya.
    if part(24) < 1 { material.blending = .transparent(opacity: .init(floatLiteral: Float(part(24)))) }
    return material
  }

  /// Disalin per byte: potongan data dari Flutter tidak dijamin rata 4 byte.
  private static func floats(_ data: Data) -> [Float] {
    var out = [Float](repeating: 0, count: data.count / 4)
    _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    return out
  }

  private static func ints(_ data: Data) -> [Int32] {
    var out = [Int32](repeating: 0, count: data.count / 4)
    _ = out.withUnsafeMutableBytes { data.copyBytes(to: $0) }
    return out
  }

  // MARK: Laporan ke Dart

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    if let error = lastError { events(error) }
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  private func countFrame() {
    renderedFrames += 1
    let now = CACurrentMediaTime()
    if now - fpsStart >= 1 {
      fps = Double(renderedFrames) / (now - fpsStart)
      renderedFrames = 0
      fpsStart = now
    }
  }

  func session(_ session: ARSession, didUpdate frame: ARFrame) {
    guard let sink = sink else { return }
    let orientation = arView.window?.windowScene?.interfaceOrientation ?? .portrait
    let size = arView.bounds.size
    if size.width <= 0 || size.height <= 0 { return }
    let camera = frame.camera
    let (tracking, issue) = ArSceneView.describe(camera.trackingState)

    var levels: [Double] = []
    for plane in planes.values {
      let world = simd_mul(plane.transform, SIMD4<Float>(plane.center.x, plane.center.y, plane.center.z, 1))
      levels.append(Double(world.y))
      levels.append(Double(plane.extent.x * plane.extent.z))
    }

    var message: [String: Any] = [
      "tracking": tracking,
      "view": ArSceneView.typed(ArSceneView.columns(camera.viewMatrix(for: orientation))),
      "projection": ArSceneView.typed(
        ArSceneView.columns(
          camera.projectionMatrix(for: orientation, viewportSize: size, zNear: 0.05, zFar: 200))),
      "planes": ArSceneView.typed(levels),
      "fps": fps,
    ]
    if let issue = issue { message["issue"] = issue }
    if restarted {
      message["restarted"] = true
      restarted = false
    }
    sink(message)
  }

  func session(_ session: ARSession, didAdd anchors: [ARAnchor]) { remember(anchors) }

  func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) { remember(anchors) }

  func session(_ session: ARSession, didRemove anchors: [ARAnchor]) {
    for anchor in anchors { planes[anchor.identifier] = nil }
  }

  func session(_ session: ARSession, didFailWithError error: Error) {
    let denied = (error as? ARError)?.code == .cameraUnauthorized
    let failure = FlutterError(
      code: denied ? "cameraDenied" : "sessionFailed", message: error.localizedDescription, details: nil)
    lastError = failure
    sink?(failure)
  }

  /// Selama interupsi (telepon masuk, kamera dipakai app lain) HP bisa bergeser tanpa terlacak.
  func sessionInterruptionEnded(_ session: ARSession) {
    planes.removeAll()
    restarted = true
  }

  private func remember(_ anchors: [ARAnchor]) {
    for case let plane as ARPlaneAnchor in anchors { planes[plane.identifier] = plane }
  }

  private static func describe(_ state: ARCamera.TrackingState) -> (String, String?) {
    switch state {
    case .normal:
      return ("normal", nil)
    case .notAvailable:
      return ("none", nil)
    case .limited(let reason):
      switch reason {
      case .initializing: return ("limited", "initializing")
      case .excessiveMotion: return ("limited", "motion")
      case .insufficientFeatures: return ("limited", "features")
      case .relocalizing: return ("limited", "relocalizing")
      @unknown default: return ("limited", "other")
      }
    }
  }

  private static func columns(_ m: simd_float4x4) -> [Double] {
    let c = [m.columns.0, m.columns.1, m.columns.2, m.columns.3]
    return c.flatMap { [Double($0.x), Double($0.y), Double($0.z), Double($0.w)] }
  }

  private static func typed(_ values: [Double]) -> FlutterStandardTypedData {
    return FlutterStandardTypedData(float64: values.withUnsafeBufferPointer { Data(buffer: $0) })
  }
}

#endif
