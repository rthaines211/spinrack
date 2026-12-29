import Flutter
import Foundation

/// PDF pages for the import, on `app.comic_reader/pdf` (Dart side:
/// `lib/services/pdf_pages.dart`).
///
/// The channel: `pageCount {path}` and `render {path, index, out}`, one at a
/// time on a background queue. Errors carry a `PdfPages.Failure` as the code.
final class PdfBridge {
  private let queue = DispatchQueue(label: "app.comic_reader.pdf", qos: .userInitiated)

  init(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.comic_reader/pdf", binaryMessenger: messenger)
      .setMethodCallHandler { [queue] call, result in
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        queue.async {
          let answer: Any?
          do {
            switch call.method {
            case "pageCount":
              answer = try PdfPages.pageCount(path)
            case "render":
              guard let index = args["index"] as? Int, let out = args["out"] as? String else {
                throw PdfPages.Failure.page
              }
              try PdfPages.render(path, index: index, to: out)
              answer = nil
            default:
              answer = FlutterMethodNotImplemented
            }
          } catch {
            let code = (error as? PdfPages.Failure) ?? .page
            answer = FlutterError(code: code.rawValue, message: "\(error)", details: nil)
          }
          DispatchQueue.main.async { result(answer) }
        }
      }
  }
}
