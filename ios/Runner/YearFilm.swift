import AVFoundation
import Accelerate
import Flutter
import Foundation

/// Writes the year's film as an H.264 MP4, a picture at a time. Dart draws the
/// pictures (`YearFilm` in `lib/widgets/look_year_film.dart`); this only
/// encodes them.
final class FilmWriter {
  enum Failure: Error { start, frame, finish }

  private let writer: AVAssetWriter
  private let input: AVAssetWriterInput
  private let adaptor: AVAssetWriterInputPixelBufferAdaptor
  private let width: Int, height: Int, fps: Int32
  private var count: Int64 = 0

  init(path: String, width: Int, height: Int, fps: Int) throws {
    let url = URL(fileURLWithPath: path)
    // AVAssetWriter doesn't write over a file.
    try? FileManager.default.removeItem(at: url)
    writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    // The start of the file says what is in it: some apps ask for that.
    writer.shouldOptimizeForNetworkUse = true
    input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoColorPropertiesKey: [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
      ],
      AVVideoCompressionPropertiesKey: [
        AVVideoAverageBitRateKey: 8_000_000,
        AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
      ],
    ])
    input.expectsMediaDataInRealTime = false
    adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
      ])
    self.width = width
    self.height = height
    self.fps = Int32(fps)
    guard writer.canAdd(input) else { throw Failure.start }
    writer.add(input)
    guard writer.startWriting() else { throw writer.error ?? Failure.start }
    writer.startSession(atSourceTime: .zero)
  }

  /// The next picture: `width * height` pixels of red, green, blue, alpha.
  func add(_ rgba: Data) throws {
    guard rgba.count == width * height * 4 else { throw Failure.frame }
    // The encoder says when it can take more. Ten seconds is a stuck one.
    var waited = 0
    while !input.isReadyForMoreMediaData {
      guard writer.status == .writing, waited < 2000 else {
        throw writer.error ?? Failure.frame
      }
      usleep(5000)
      waited += 1
    }
    guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? Failure.frame }
    var made: CVPixelBuffer?
    CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
    guard let buffer = made else { throw Failure.frame }
    CVPixelBufferLockBaseAddress(buffer, [])
    let copied = rgba.withUnsafeBytes { bytes -> Bool in
      guard let from = bytes.baseAddress, let to = CVPixelBufferGetBaseAddress(buffer) else {
        return false
      }
      var source = vImage_Buffer(
        data: UnsafeMutableRawPointer(mutating: from), height: vImagePixelCount(height),
        width: vImagePixelCount(width), rowBytes: width * 4)
      var target = vImage_Buffer(
        data: to, height: vImagePixelCount(height), width: vImagePixelCount(width),
        rowBytes: CVPixelBufferGetBytesPerRow(buffer))
      let toBGRA: [UInt8] = [2, 1, 0, 3]
      return vImagePermuteChannels_ARGB8888(
        &source, &target, toBGRA, vImage_Flags(kvImageNoFlags)) == kvImageNoError
    }
    CVPixelBufferUnlockBaseAddress(buffer, [])
    guard copied,
      adaptor.append(buffer, withPresentationTime: CMTime(value: count, timescale: fps))
    else { throw writer.error ?? Failure.frame }
    count += 1
  }

  func finish(_ done: @escaping (Error?) -> Void) {
    input.markAsFinished()
    writer.endSession(atSourceTime: CMTime(value: count, timescale: fps))
    writer.finishWriting { [writer] in
      done(writer.status == .completed ? nil : writer.error ?? Failure.finish)
    }
  }

  /// Stops and deletes what was written.
  func cancel() {
    if writer.status == .writing { writer.cancelWriting() }
  }
}

/// `FilmWriter` on `app.comic_reader/film` (Dart side:
/// `lib/services/film_writer.dart`): `start {path, width, height, fps}`,
/// `add <bytes>`, `finish` and `cancel`, one film at a time, in order, on a
/// background queue.
final class FilmBridge {
  private let queue = DispatchQueue(label: "app.comic_reader.film", qos: .userInitiated)
  /// Only touched on [queue].
  private var film: FilmWriter?

  init(messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "app.comic_reader/film", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        guard let self else { return result(nil) }
        self.queue.async { self.handle(call) { answer in DispatchQueue.main.async { result(answer) } } }
      }
  }

  private func handle(_ call: FlutterMethodCall, _ answer: @escaping (Any?) -> Void) {
    func failed(_ error: Error) {
      film?.cancel()
      film = nil
      answer(FlutterError(code: "film", message: "\(error)", details: nil))
    }
    do {
      switch call.method {
      case "start":
        guard let args = call.arguments as? [String: Any], let path = args["path"] as? String,
          let width = args["width"] as? Int, let height = args["height"] as? Int,
          let fps = args["fps"] as? Int
        else { throw FilmWriter.Failure.start }
        film?.cancel()
        film = nil
        film = try FilmWriter(path: path, width: width, height: height, fps: fps)
        answer(nil)
      case "add":
        guard let film, let bytes = call.arguments as? FlutterStandardTypedData else {
          throw FilmWriter.Failure.frame
        }
        try autoreleasepool { try film.add(bytes.data) }
        answer(nil)
      case "finish":
        guard let done = film else { throw FilmWriter.Failure.finish }
        film = nil
        done.finish { error in
          answer(error.map { FlutterError(code: "film", message: "\($0)", details: nil) })
        }
      case "cancel":
        film?.cancel()
        film = nil
        answer(nil)
      default:
        answer(FlutterMethodNotImplemented)
      }
    } catch {
      failed(error)
    }
  }
}
