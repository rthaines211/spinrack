import StoreKit
import StoreKitTest
import UIKit
import XCTest

/// What Pro's Dart side (lib/services/pro_store.dart, pro_provider.dart) counts
/// on StoreKit to do, tried against Apple's local test store: no Apple Account,
/// no network, nothing charged. Run with `make pro-tests`.
///
/// Dart itself isn't run here: test/providers/pro_provider_test.dart tries it
/// with a fake store that behaves as these tests say the real one does.
@MainActor
final class ProPurchaseTests: XCTestCase {
  private let pro = "com.ryanhaines.gutter.pro"
  private var session: SKTestSession!

  override func setUp() async throws {
    continueAfterFailure = false
    session = try SKTestSession(configurationFileNamed: "Pro")
    session.resetToDefaultState()
    session.clearTransactions()
    session.disableDialogs = true
  }

  override func tearDown() async throws {
    session?.clearTransactions()
    session?.resetToDefaultState()
    session = nil
  }

  func testThePriceIsTheOneInTheStore() async throws {
    let product = try await proProduct()
    XCTAssertEqual(product.price, Decimal(string: "12.99"))
    XCTAssertEqual(product.type, .nonConsumable)
  }

  /// A finished purchase isn't sent again, but stays an entitlement: how Pro
  /// unlocks by itself after a reinstall, or on a second device.
  func testBuyingUnlocksForGood() async throws {
    let bought = try await buy()
    await bought.finish()

    let owned = await entitlement()
    XCTAssertEqual(owned?.id, bought.id)
    XCTAssertNil(try revocationDate(in: bought))
    var unfinished = 0
    for await _ in Transaction.unfinished { unfinished += 1 }
    XCTAssertEqual(unfinished, 0)
  }

  /// `isRevoked` looks for `revocationDate` in the transaction's JSON, and a
  /// refund must also end the entitlement, or the next launch unlocks Pro again.
  func testARefundTakesProBack() async throws {
    let bought = try await buy()
    await bought.finish()

    let update = nextUpdate { $0.revocationDate != nil }
    try session.refundTransaction(identifier: UInt(bought.id))
    let refunded = try await value(of: update, orFail: "no update after the refund")

    XCTAssertEqual(refunded.productID, pro)
    XCTAssertNotNil(try revocationDate(in: refunded))
    let owned = await entitlement()
    XCTAssertNil(owned)
  }

  /// Pending unlocks nothing; the approval arrives as an update.
  func testAskToBuyUnlocksWhenApproved() async throws {
    session.askToBuyEnabled = true
    try await askToBuy()

    let update = nextUpdate { $0.revocationDate == nil }
    let request = try XCTUnwrap(session.allTransactions().first)
    try session.approveAskToBuyTransaction(identifier: request.identifier)
    let approved = try await value(of: update, orFail: "no update after the approval")

    XCTAssertEqual(approved.productID, pro)
    await approved.finish()
    let owned = await entitlement()
    XCTAssertEqual(owned?.id, approved.id)
  }

  func testAskToBuyUnlocksNothingWhenDeclined() async throws {
    session.askToBuyEnabled = true
    try await askToBuy()

    let request = try XCTUnwrap(session.allTransactions().first)
    try session.declineAskToBuyTransaction(identifier: request.identifier)
    let owned = await entitlement()
    XCTAssertNil(owned)
  }

  // MARK: - Helpers

  private func proProduct() async throws -> Product {
    let products = try await Product.products(for: [pro])
    return try XCTUnwrap(products.first, "Pro.storekit isn't in use")
  }

  /// Like the app: bought from its window. Without one, a purchase never ends
  /// on newer simulators.
  private func purchase() async throws -> Product.PurchaseResult {
    let product = try await proProduct()
    let scene = try XCTUnwrap(
      UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    return try await product.purchase(confirmIn: scene)
  }

  private func buy() async throws -> Transaction {
    guard case .success(let result) = try await purchase() else {
      throw Failed(why: "the purchase didn't go through")
    }
    return try result.payloadValue
  }

  private func askToBuy() async throws {
    guard case .pending = try await purchase() else {
      throw Failed(why: "the purchase didn't wait for approval")
    }
    let owned = await entitlement()
    XCTAssertNil(owned)
  }

  /// What `ProStore.owned` and a silent restore see.
  private func entitlement() async -> Transaction? {
    for await result in Transaction.currentEntitlements {
      if case .verified(let transaction) = result, transaction.productID == pro {
        return transaction
      }
    }
    return nil
  }

  /// Listens before the thing that should cause the update is done.
  private func nextUpdate(
    where wanted: @escaping @Sendable (Transaction) -> Bool
  ) -> Task<Transaction?, Never> {
    let pro = self.pro
    return Task.detached {
      for await update in Transaction.updates {
        if case .verified(let transaction) = update, transaction.productID == pro,
          wanted(transaction)
        {
          return transaction
        }
      }
      return nil
    }
  }

  private func value(
    of update: Task<Transaction?, Never>, orFail why: String
  ) async throws -> Transaction {
    // Cancelling ends the wait for updates.
    let limit = Task.detached {
      try await Task.sleep(for: .seconds(30))
      update.cancel()
    }
    defer { limit.cancel() }
    guard let transaction = await update.value else { throw Failed(why: why) }
    return transaction
  }

  private func revocationDate(in transaction: Transaction) throws -> Any? {
    let json = try JSONSerialization.jsonObject(with: transaction.jsonRepresentation)
    return try XCTUnwrap(json as? [String: Any])["revocationDate"]
  }

  private struct Failed: Error, CustomStringConvertible {
    let why: String
    var description: String { why }
  }
}
