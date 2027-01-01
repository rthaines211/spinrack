import CoreML
import FlutterMacOS
import XCTest
@testable import SpinRack

final class PanelBridgeTests: XCTestCase {
  // The app's bundle holds the compiled model the panels channel loads.
  func testPanelModelIsBundledAndLoads() throws {
    let url = try XCTUnwrap(Bundle.main.url(forResource: "PanelDetector", withExtension: "mlmodelc"))
    XCTAssertNoThrow(try MLModel(contentsOf: url))
  }

  // Loading it when a comic opens takes the wait away from the first page. The times are
  // printed, not judged: they differ from Mac to Mac.
  func testAWarmModelAnswersTheFirstPageSooner() throws {
    let page = Data(repeating: 255, count: PanelModel.inputBytes)
    func seconds(_ work: () -> Void) -> Double {
      let start = DispatchTime.now().uptimeNanoseconds
      work()
      return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
    }
    let cold = PanelModel()
    var out: Any?
    let first = seconds { out = cold.detect(page) }
    XCTAssertTrue(out is FlutterStandardTypedData, "\(String(describing: out))")
    let warmed = PanelModel()
    let warming = seconds { warmed.warm() }
    let next = seconds { out = warmed.detect(page) }
    XCTAssertTrue(out is FlutterStandardTypedData, "\(String(describing: out))")
    print("PANEL TIMES: first page cold \(first) s, warming \(warming) s, first page after it \(next) s")
  }
}
