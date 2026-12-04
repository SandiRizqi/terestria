import CoreGraphics
import Flutter
import UIKit

/// Render basemap PDF per tile (tasks/spec-pdf-tiles.md §2.5). Kontrak SAMA
/// dengan Android `PdfTilesPlugin.kt`; klien Dart: `pdf_tile_renderer.dart`.
///
/// Channel: io.github.sandirizqi.terestria/pdf_tiles
///   open({path}) → {docId, pages: [{widthPts, heightPts}]}
///   renderTile({docId, page, left, top, width, height, sizePx}) → PNG bytes
///     area dalam pt halaman (sesudah rotasi halaman), origin kiri-atas;
///     bagian di luar halaman transparan
///   close({docId})
/// Error codes: FILE_NOT_FOUND, INVALID_DOC, INVALID_PAGE, OUT_OF_MEMORY, RENDER_ERROR.
///
/// Setiap dokumen punya serial queue sendiri; semua kerja di queue itu,
/// hasil dikirim di main thread.
final class PdfTilesPlugin: NSObject {
  static let channelName = "io.github.sandirizqi.terestria/pdf_tiles"

  private final class Doc {
    let queue: DispatchQueue
    let document: CGPDFDocument

    init(queue: DispatchQueue, document: CGPDFDocument) {
      self.queue = queue
      self.document = document
    }
  }

  private struct PluginError: Error {
    let code: String
    let message: String
  }

  private var docs: [Int: Doc] = [:]
  private var nextId = 1
  private let lock = NSLock()
  private var channel: FlutterMethodChannel?

  func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: PdfTilesPlugin.channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handle(call, result: result)
    }
    self.channel = channel
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "open": open(args, result: result)
    case "renderTile": renderTile(args, result: result)
    case "close": close(args, result: result)
    default: result(FlutterMethodNotImplemented)
    }
  }

  /// Jalankan [block] lalu kirim hasil/error ke Dart di main thread.
  private func reply(_ result: @escaping FlutterResult, _ block: () throws -> Any?) {
    let outcome: Any?
    do {
      outcome = try block()
    } catch let e as PluginError {
      outcome = FlutterError(code: e.code, message: e.message, details: nil)
    } catch {
      outcome = FlutterError(code: "RENDER_ERROR", message: error.localizedDescription, details: nil)
    }
    DispatchQueue.main.async { result(outcome) }
  }

  // MARK: - open

  private func open(_ args: [String: Any], result: @escaping FlutterResult) {
    guard let path = args["path"] as? String else {
      result(FlutterError(code: "INVALID_ARGS", message: "path is required", details: nil))
      return
    }
    let queue = DispatchQueue(label: "terestria.pdf_tiles.doc", qos: .userInitiated)
    queue.async {
      self.reply(result) {
        guard FileManager.default.fileExists(atPath: path) else {
          throw PluginError(code: "FILE_NOT_FOUND", message: "PDF file not found")
        }
        guard let document = CGPDFDocument(URL(fileURLWithPath: path) as CFURL) else {
          throw PluginError(code: "RENDER_ERROR", message: "The PDF could not be opened")
        }
        var pages: [[String: Double]] = []
        if document.numberOfPages > 0 {
          for i in 1...document.numberOfPages {
            let size = document.page(at: i).map(PdfTilesPlugin.displaySize) ?? .zero
            pages.append(["widthPts": Double(size.width), "heightPts": Double(size.height)])
          }
        }
        self.lock.lock()
        let id = self.nextId
        self.nextId += 1
        self.docs[id] = Doc(queue: queue, document: document)
        self.lock.unlock()
        return ["docId": id, "pages": pages] as [String: Any]
      }
    }
  }

  /// Ukuran halaman seperti ditampilkan: crop box, ditukar bila diputar 90/270.
  private static func displaySize(_ page: CGPDFPage) -> CGSize {
    let box = page.getBoxRect(.cropBox)
    let rotated = abs(page.rotationAngle) % 180 == 90
    return rotated ? CGSize(width: box.height, height: box.width) : box.size
  }

  // MARK: - renderTile

  private func renderTile(_ args: [String: Any], result: @escaping FlutterResult) {
    let id = (args["docId"] as? NSNumber)?.intValue ?? -1
    lock.lock()
    let doc = docs[id]
    lock.unlock()
    guard let doc = doc else {
      result(FlutterError(code: "INVALID_DOC", message: "Document \(id) is not open", details: nil))
      return
    }
    let pageIndex = (args["page"] as? NSNumber)?.intValue ?? 0
    let left = CGFloat((args["left"] as? NSNumber)?.doubleValue ?? 0)
    let top = CGFloat((args["top"] as? NSNumber)?.doubleValue ?? 0)
    let width = CGFloat((args["width"] as? NSNumber)?.doubleValue ?? 0)
    let height = CGFloat((args["height"] as? NSNumber)?.doubleValue ?? 0)
    let size = (args["sizePx"] as? NSNumber)?.intValue ?? 512

    doc.queue.async {
      self.reply(result) {
        try autoreleasepool {
          try PdfTilesPlugin.render(
            doc.document, pageIndex: pageIndex,
            area: CGRect(x: left, y: top, width: width, height: height), size: size)
        }
      }
    }
  }

  private static func render(
    _ document: CGPDFDocument, pageIndex: Int, area: CGRect, size: Int
  ) throws -> FlutterStandardTypedData {
    guard pageIndex >= 0, pageIndex < document.numberOfPages,
          let page = document.page(at: pageIndex + 1) else {
      throw PluginError(code: "INVALID_PAGE", message: "Page \(pageIndex) does not exist")
    }
    guard area.width > 0, area.height > 0, size > 0 else {
      throw PluginError(code: "RENDER_ERROR", message: "Invalid tile area")
    }
    guard let ctx = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
      throw PluginError(code: "OUT_OF_MEMORY", message: "Not enough memory to render the tile")
    }
    ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // Titik halaman p (pt, kiri-atas) → piksel (p - kiri-atas area) × skala.
    // CGContext berorigin kiri-bawah, jadi sumbu y dibalik.
    let page_ = displaySize(page)
    let s = CGFloat(size)
    let sx = s / area.width
    let sy = s / area.height
    ctx.translateBy(x: -area.minX * sx, y: s - (page_.height - area.minY) * sy)
    ctx.scaleBy(x: sx, y: sy)
    // Bagian di luar halaman tetap transparan.
    ctx.clip(to: CGRect(origin: .zero, size: page_))
    // Crop box (dengan rotasinya) → (0,0)-(w,h) y-ke-atas, skala 1.
    ctx.concatenate(page.getDrawingTransform(
      .cropBox, rect: CGRect(origin: .zero, size: page_), rotate: 0,
      preserveAspectRatio: true))
    ctx.drawPDFPage(page)

    guard let image = ctx.makeImage(),
          let png = UIImage(cgImage: image).pngData() else {
      throw PluginError(code: "RENDER_ERROR", message: "The tile could not be encoded")
    }
    return FlutterStandardTypedData(bytes: png)
  }

  // MARK: - close

  private func close(_ args: [String: Any], result: @escaping FlutterResult) {
    let id = (args["docId"] as? NSNumber)?.intValue ?? -1
    lock.lock()
    let doc = docs.removeValue(forKey: id)
    lock.unlock()
    guard let doc = doc else {
      result(nil)
      return
    }
    // Lewat queue dokumen: menunggu render yang sedang berjalan selesai; dokumen
    // dilepas saat referensi terakhir hilang.
    doc.queue.async {
      DispatchQueue.main.async { result(nil) }
    }
  }
}
