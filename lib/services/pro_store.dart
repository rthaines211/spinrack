import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:in_app_purchase_storekit/store_kit_2_wrappers.dart';

import '../config/flavor.dart';
import '../config/platform.dart';

/// The one-time Pro unlock (non-consumable, $12.99 in App Store Connect).
const proProductId = 'com.ryanhaines.gutter.pro';

/// Whether Pro can be unlocked with an Apple offer code in the app. Play's
/// codes are typed in Play itself, and the Mac app sells nothing.
bool get canRedeemCode => isStore && !isAndroid && !isMac;

/// True when the store took [purchase] back: a refund, or a family member who
/// no longer shares it. StoreKit sends these as `purchased`, with the date in
/// the transaction's JSON.
bool isRevoked(PurchaseDetails purchase) {
  try {
    final json = jsonDecode(purchase.verificationData.localVerificationData);
    return json is Map && json['revocationDate'] != null;
  } on FormatException {
    return false;
  }
}

/// StoreKit, narrowed to what Pro needs, so tests can fake it.
abstract class ProStore {
  Stream<List<PurchaseDetails>> get purchases;
  Future<ProductDetails?> product();
  Future<void> buy(ProductDetails product);

  /// Sends what this account owns, as far as the device knows, to
  /// [purchases]. Shows nothing.
  Future<void> restore();

  /// Asks the App Store for the account's purchases again. Apple may ask for
  /// a sign-in, so only after a tap.
  Future<void> sync();

  /// Apple's own sheet for typing an offer code. A code that works comes on
  /// [purchases], like any purchase. Closing the sheet is not an error.
  Future<void> redeemCode();

  /// Whether this account owns Pro now (not refunded), as far as the device
  /// knows.
  Future<bool> owned();
  Future<void> complete(PurchaseDetails purchase);
}

class InAppPurchaseProStore implements ProStore {
  InAppPurchase get _iap => InAppPurchase.instance;

  @override
  Stream<List<PurchaseDetails>> get purchases => _iap.purchaseStream;

  @override
  Future<ProductDetails?> product() async {
    if (!await _iap.isAvailable()) return null;
    final res = await _iap.queryProductDetails({proProductId});
    return res.productDetails.firstOrNull;
  }

  @override
  Future<void> buy(ProductDetails product) =>
      _iap.buyNonConsumable(purchaseParam: PurchaseParam(productDetails: product));

  @override
  Future<void> restore() => _iap.restorePurchases();

  // Play's restore already asks the store.
  @override
  Future<void> sync() async {
    if (!isAndroid) await AppStore().sync();
  }

  @override
  Future<void> redeemCode() async {
    try {
      await AppStore().presentOfferCodeRedeemSheet();
    } on PlatformException catch (e) {
      // The plugin passes StoreKit's own error on as the code.
      if (!e.code.contains('userCancelled')) rethrow;
    }
  }

  @override
  Future<bool> owned() async => (await SK2Transaction.currentEntitlements())
      .any((t) => t.productId == proProductId);

  @override
  Future<void> complete(PurchaseDetails purchase) => _iap.completePurchase(purchase);
}
