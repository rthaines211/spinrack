import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/flavor.dart';
import '../config/platform.dart';
import '../services/local_import.dart' show sampleComicId;
import '../services/pro_offers.dart';
import '../services/pro_store.dart';
import 'providers.dart';

const _unlockedKey = 'pro_unlocked';

/// How many issues guided zoom works in without Pro.
const zoomTrialIssues = 3;

/// The trial issues' ids, oldest first.
const zoomTrialKey = 'zoom_trial_comics';

/// 1.0.6 and earlier kept the one free issue here; it counts as the first.
const _legacyZoomTrialKey = 'zoom_trial_comic';

/// Set once guided zoom was turned on for the sample comic.
const zoomSampleKey = 'zoom_sample_started';

List<String> _savedZoomTrial(SharedPreferences prefs) {
  final list = prefs.getStringList(zoomTrialKey);
  if (list != null) return list;
  final legacy = prefs.getString(_legacyZoomTrialKey);
  return legacy == null ? const [] : [legacy];
}

/// The free issues used so far. The sample comic is free besides them (up to
/// 1.2 it took one, which this gives back).
List<String> zoomTrialComics(SharedPreferences prefs) => [
      for (final id in _savedZoomTrial(prefs))
        if (id != sampleComicId) id,
    ];

void _addZoomTrialComic(SharedPreferences prefs, String comicId) =>
    prefs.setStringList(zoomTrialKey, [...zoomTrialComics(prefs), comicId]);

/// True when [comicId] is one of the free guided-zoom issues. Claims nothing.
bool inZoomTrial(SharedPreferences prefs, String comicId) =>
    comicId == sampleComicId || zoomTrialComics(prefs).contains(comicId);

/// Guided zoom without Pro: it works in [zoomTrialIssues] issues, the first
/// ones it is on in. True when [comicId] is one of them; claims it when
/// there is room.
// ponytail: kept in prefs, so a reinstall gives the free issues again.
bool zoomTrialCovers(SharedPreferences prefs, String comicId) {
  if (inZoomTrial(prefs, comicId)) return true;
  final trial = zoomTrialComics(prefs);
  if (trial.length >= zoomTrialIssues) return false;
  _addZoomTrialComic(prefs, comicId);
  return true;
}

/// Without Pro, the first issue opened starts with guided zoom on, so the
/// trial is felt, not hidden in Aa. True when this call claims the trial
/// for [comicId]; false once any issue has it (the setting then stays as
/// the reader left it, so turning zoom off is respected). The sample comic
/// starts with it on too, and uses none of the free issues.
bool claimZoomTrial(SharedPreferences prefs, String comicId) {
  if (_savedZoomTrial(prefs).isNotEmpty) return false;
  if (prefs.getBool(zoomSampleKey) ?? false) return false;
  if (comicId == sampleComicId) {
    prefs.setBool(zoomSampleKey, true);
    return true;
  }
  _addZoomTrialComic(prefs, comicId);
  return true;
}

/// True when [comicId] is the last free guided-zoom issue: leaving it
/// finished is the moment to offer Pro.
bool isLastZoomTrialIssue(SharedPreferences prefs, String comicId) {
  final trial = zoomTrialComics(prefs);
  return trial.length >= zoomTrialIssues && trial.last == comicId;
}

/// The note shown when guided zoom is on in a free issue.
String zoomTrialNote(SharedPreferences prefs, String comicId) {
  if (comicId == sampleComicId) {
    return 'Guided zoom is free in this sample and in $zoomTrialIssues more '
        'issues. It is part of Pro.';
  }
  final n = zoomTrialComics(prefs).indexOf(comicId) + 1;
  return 'Guided zoom is free for this issue ($n of $zoomTrialIssues). '
      'It is part of Pro.';
}

const zoomTrialOver =
    'Guided zoom was free for $zoomTrialIssues issues. It is part of Pro.';

/// The paywall line when the last free issue is finished.
const zoomTrialLast =
    'That was your last free issue of guided zoom. Pro keeps it on in every comic.';

const _trialOfferKey = 'zoom_trial_offer_shown';

/// Whether the end of the free issues has offered Pro already.
bool zoomTrialOffered(SharedPreferences prefs) =>
    prefs.getBool(_trialOfferKey) ?? false;

/// True the first time the zoom trial ends (the last free issue finished,
/// or else the next issue opened): show the paywall that once, a short note
/// after that. Not while [mayOffer] says to rest: it then stays due.
bool takeZoomTrialOffer(SharedPreferences prefs) {
  if (zoomTrialOffered(prefs) || !mayOffer(prefs)) return false;
  prefs.setBool(_trialOfferKey, true);
  offerSeen(prefs);
  return true;
}

/// Page curl without Pro works in this many issues.
const curlTrialIssues = 1;
const curlTrialKey = 'curl_trial_comics';

List<String> _curlTrialComics(SharedPreferences prefs) =>
    prefs.getStringList(curlTrialKey) ?? const [];

/// True if [comicId] is one of the free curl issues. Claims nothing.
bool inCurlTrial(SharedPreferences prefs, String comicId) =>
    _curlTrialComics(prefs).contains(comicId);

/// Page curl without Pro: true for a free issue, and claims one if there is room.
bool curlTrialCovers(SharedPreferences prefs, String comicId) {
  final trial = _curlTrialComics(prefs);
  if (trial.contains(comicId)) return true;
  if (trial.length >= curlTrialIssues) return false;
  prefs.setStringList(curlTrialKey, [...trial, comicId]);
  return true;
}

bool isLastCurlTrialIssue(SharedPreferences prefs, String comicId) {
  final trial = _curlTrialComics(prefs);
  return trial.length >= curlTrialIssues && trial.last == comicId;
}

const curlTrialNote = 'Page curl is free for this issue. It is part of Pro.';
const curlTrialOver = 'Page curl was free for one issue. It is part of Pro.';
const curlTrialLast =
    'That was your free issue of page curl. Pro keeps it in every comic.';

const _curlOfferKey = 'curl_trial_offer_shown';

/// True once: the first time the curl trial ends and [mayOffer] allows it.
bool takeCurlTrialOffer(SharedPreferences prefs) {
  if ((prefs.getBool(_curlOfferKey) ?? false) || !mayOffer(prefs)) return false;
  prefs.setBool(_curlOfferKey, true);
  offerSeen(prefs);
  return true;
}

/// The trial offer finished issue [comicId] is due, or null. Marks nothing as
/// shown: [trialExitOffer] does.
String? trialOfferDue(SharedPreferences prefs, String comicId,
    {required bool zoomOn, required bool curlOn}) {
  if (!mayOffer(prefs)) return null;
  if (zoomOn &&
      isLastZoomTrialIssue(prefs, comicId) &&
      !(prefs.getBool(_trialOfferKey) ?? false)) {
    return zoomTrialLast;
  }
  if (curlOn &&
      isLastCurlTrialIssue(prefs, comicId) &&
      !(prefs.getBool(_curlOfferKey) ?? false)) {
    return curlTrialLast;
  }
  return null;
}

/// The trial offer for leaving finished issue [comicId], or null. One per
/// exit: the zoom offer first, then curl; the one not shown waits.
String? trialExitOffer(SharedPreferences prefs, String comicId,
    {required bool zoomOn, required bool curlOn}) {
  final due = trialOfferDue(prefs, comicId, zoomOn: zoomOn, curlOn: curlOn);
  if (due == zoomTrialLast) takeZoomTrialOffer(prefs);
  if (due == curlTrialLast) takeCurlTrialOffer(prefs);
  return due;
}

/// How many server downloads work without Pro.
const freeDownloads = 3;

/// The free downloads' keys (source id + comic id), so retrying a failed
/// one doesn't use another.
const freeDownloadsKey = 'free_downloads';

int freeDownloadsLeft(SharedPreferences prefs) =>
    (freeDownloads - (prefs.getStringList(freeDownloadsKey)?.length ?? 0))
        .clamp(0, freeDownloads);

/// Without Pro: what happens to a download of [keys].
enum FreeDownload {
  /// Allowed; [freeDownloadsLeft] says how many are left.
  allowed,

  /// Allowed, and that used the last free download.
  last,

  /// Not allowed: more than are left (or none are left).
  over,
}

/// Uses free downloads for [keys] when there are enough left. Keys that
/// already had one (a retry) are free again.
// ponytail: kept in prefs, so a reinstall gives the free downloads again.
FreeDownload useFreeDownloads(SharedPreferences prefs, Iterable<String> keys) {
  final used = prefs.getStringList(freeDownloadsKey) ?? const <String>[];
  final fresh = keys.where((k) => !used.contains(k)).toSet();
  if (fresh.isEmpty) return FreeDownload.allowed;
  if (fresh.length > freeDownloads - used.length) return FreeDownload.over;
  final now = [...used, ...fresh];
  prefs.setStringList(freeDownloadsKey, now);
  return now.length >= freeDownloads ? FreeDownload.last : FreeDownload.allowed;
}

/// The free downloads whose comic arrived, so they stay used.
const _landedDownloadsKey = 'free_downloads_landed';

/// The comic of the download [key] (source id + comic id) is here.
void freeDownloadLanded(SharedPreferences prefs, String key) {
  final landed = prefs.getStringList(_landedDownloadsKey) ?? const <String>[];
  final used = prefs.getStringList(freeDownloadsKey) ?? const <String>[];
  if (!used.contains(key) || landed.contains(key)) return;
  prefs.setStringList(_landedDownloadsKey, [...landed, key]);
}

/// The download [key] failed or was cancelled: its free one can be used
/// again. Not when that comic arrived before (deleted, and fetched again):
/// deleting would otherwise make room for another.
void returnFreeDownload(SharedPreferences prefs, String key) {
  if (prefs.getStringList(_landedDownloadsKey)?.contains(key) ?? false) return;
  final used = prefs.getStringList(freeDownloadsKey) ?? const <String>[];
  if (!used.contains(key)) return;
  prefs.setStringList(freeDownloadsKey, [...used]..remove(key));
}

/// True when a free try is nearly over, so a Pro offer can come soon: this
/// is, or the next is, the last free issue of guided zoom or page curl, or
/// the last free download.
bool trialNearlyOver(SharedPreferences prefs) =>
    (zoomTrialComics(prefs).length >= zoomTrialIssues &&
        !(prefs.getBool(_trialOfferKey) ?? false)) ||
    (_curlTrialComics(prefs).length >= curlTrialIssues &&
        !(prefs.getBool(_curlOfferKey) ?? false)) ||
    freeDownloadsLeft(prefs) == 1;

final proStoreProvider = Provider<ProStore>((ref) => InAppPurchaseProStore());
final proMarkProvider = Provider<ProMark>((ref) => const ProMark());

/// How often an unlocked Pro is checked with StoreKit.
const proCheckEvery = Duration(days: 7);

/// An unlock that came with a backup, which this device's Apple Account never
/// turned out to own, ends after this many checks that reached the App Store.
const proUnprovenChecks = 4;

/// How long Restore waits for a purchase after the App Store has answered: it
/// can reach the device a moment later.
const restoreWait = Duration(seconds: 6);

/// Whether Pro is unlocked. The personal build always is. The store build
/// starts from the cached flag (so Pro works offline) and listens to
/// StoreKit for purchases, restores and refunds.
class ProNotifier extends Notifier<bool> {
  @override
  bool build() {
    // The Mac app has no IAP: it is always Pro.
    if (!isStore || isMac) return true;
    final store = ref.read(proStoreProvider);
    final sub = store.purchases.listen(_onPurchases);
    ref.onDispose(sub.cancel);
    final saved = ref.read(sharedPrefsProvider).getBool(_unlockedKey) ?? false;
    // Ask for owned purchases (no UI). StoreKit re-delivers only unfinished
    // ones, so Pro bought on another device, or before a reinstall, would stay
    // locked here until Restore. Play re-delivers nothing: one finished while
    // the app was closed unlocks, and an unacknowledged one is acknowledged
    // before Play refunds it (3 days).
    if (isAndroid || !saved) store.restore().catchError((_) {});
    if (saved) scheduleMicrotask(checkOwned);
    return saved;
  }

  Future<void> _onPurchases(List<PurchaseDetails> purchases) async {
    final store = ref.read(proStoreProvider);
    for (final p in purchases) {
      if (p.productID == proProductId) {
        final bought = p.status == PurchaseStatus.purchased ||
            p.status == PurchaseStatus.restored;
        if (bought && isRevoked(p)) {
          // Another purchase can still stand: bought again after a refund, or
          // shared by family. When StoreKit can't say, Pro stays.
          if (!await store.owned().catchError((_) => true)) await _set(false);
          ref.read(proWaitingProvider.notifier).set(false);
        } else if (bought) {
          foundByItself = !state &&
              !_restoreAsked &&
              p.status == PurchaseStatus.restored;
          await _unlock();
        } else if (p.status == PurchaseStatus.pending) {
          // Anything else (a second try that was closed) leaves the first
          // request with the parent.
          ref.read(proWaitingProvider.notifier).set(true);
        }
      }
      // StoreKit re-delivers every uncompleted transaction on launch; on
      // Play, completing acknowledges. Play can't acknowledge a pending
      // (cash, slow card) purchase: it comes again as purchased.
      if (p.pendingCompletePurchase && p.status != PurchaseStatus.pending) {
        await store.complete(p);
      }
    }
  }

  Future<void> _set(bool pro) async {
    state = pro;
    await ref.read(sharedPrefsProvider).setBool(_unlockedKey, pro);
  }

  /// The store says this account owns Pro.
  Future<void> _unlock() async {
    ref.read(proWaitingProvider.notifier).set(false);
    // Not waited for: a slow keychain must not hold up finishing a purchase.
    ref.read(proMarkProvider).set().catchError((_) {});
    ref.read(sharedPrefsProvider).remove(_unprovenKey);
    await _set(true);
  }

  /// Unlocks Pro when this account already owns it, as far as the device
  /// knows. True when it is unlocked. Play sends what is owned to the
  /// purchase stream instead.
  Future<bool> _unlockOwned() async {
    if (!state &&
        !isAndroid &&
        await ref.read(proStoreProvider).owned().catchError((_) => false)) {
      await _unlock();
    }
    return state;
  }

  /// Once a week, for an unlocked Pro: a refund that never reached the app,
  /// and an unlock that came with someone else's backup. Only proof locks: a
  /// purchase that was taken back, or [proUnprovenChecks] weeks without one
  /// on a device that never saw one. No connection and no answer keep Pro.
  @visibleForTesting
  Future<void> checkOwned() async {
    try {
      if (!state || isAndroid) return;
      final prefs = ref.read(sharedPrefsProvider);
      final store = ref.read(proStoreProvider);
      final mark = ref.read(proMarkProvider);
      final now = proCheckClock();
      if (prefs.getInt(_checkedKey) case final last?) {
        final age = now.difference(DateTime.fromMillisecondsSinceEpoch(last));
        // Not from the future: the clock was wrong.
        if (!age.isNegative && age < proCheckEvery) return;
      }
      if (await store.owned()) {
        await mark.set();
        await prefs.remove(_unprovenKey);
      } else if (await store.refunded()) {
        await _set(false);
      } else if (!await mark.isSet()) {
        if (await store.product() == null) return; // offline: next launch
        final times = (prefs.getInt(_unprovenKey) ?? 0) + 1;
        await prefs.setInt(_unprovenKey, times);
        if (times >= proUnprovenChecks) {
          await prefs.remove(_unprovenKey);
          await _set(false);
        }
      }
      await prefs.setInt(_checkedKey, now.millisecondsSinceEpoch);
    } catch (_) {
      // StoreKit or the keychain can't say: Pro stays, and the next launch
      // asks again.
    }
  }

  static const _checkedKey = 'pro_checked_at';
  static const _unprovenKey = 'pro_unproven_checks';

  ProductDetails? _known;
  bool _asking = false;

  /// The last answer of [product] since the app started: a price to show
  /// while asking again. Buying always asks.
  ProductDetails? get knownProduct => _known;

  /// The Pro product (for its localized price), or null when the store
  /// can't be reached.
  Future<ProductDetails?> get product async =>
      await ref.read(proStoreProvider).product().then((p) {
        if (p != null) _known = p;
        return p;
      });

  /// Gets the price before an offer needs it, so the Pro page doesn't open
  /// on a waiting box. Says nothing when the store can't be reached.
  Future<void> fetchPriceEarly() async {
    if (state || _asking || _known != null) return;
    _asking = true;
    try {
      await product;
    } catch (_) {
      // The Pro page asks again, and says so.
    } finally {
      _asking = false;
    }
  }

  Future<void>? _buying;
  DateTime? _buyingSince;

  /// Buys Pro, or unlocks it when this account owns it already (bought on
  /// another device a moment ago). A second call while one is on its way joins
  /// it, from whichever page; after a minute it may try again, because a
  /// purchase StoreKit never answers must not block buying for good.
  /// Throws [StoreUnreachable] when the store can't be reached.
  Future<void> buy() {
    final now = proCheckClock();
    if (_buying case final running?
        when now.difference(_buyingSince!).inSeconds < 60) {
      return running;
    }
    _buyingSince = now;
    late final Future<void> mine;
    return _buying = mine = _buy().whenComplete(() {
      if (identical(_buying, mine)) _buying = null;
    });
  }

  Future<void> _buy() async {
    if (await _unlockOwned()) return;
    final store = ref.read(proStoreProvider);
    final p = await store.product();
    if (p == null) throw const StoreUnreachable();
    try {
      await store.buy(p);
    } catch (_) {
      // StoreKit refuses while an earlier purchase isn't finished: that one
      // counts.
      if (!await _unlockOwned()) rethrow;
    }
  }

  Future<void> restore() {
    _restoreAsked = true;
    return ref.read(proStoreProvider).restore();
  }

  /// Someone asked for their purchase, so what it brings is no surprise.
  bool _restoreAsked = false;

  /// Pro was unlocked by the quiet look at launch: a new device, or a
  /// reinstall. `ProFoundNote` says so.
  bool foundByItself = false;

  /// The test menu: Pro on or off, without a store.
  void setForTesting(bool pro) {
    if (!storeBuild) _set(pro);
  }

  /// Restore Purchases was tapped: what the device knows first, then the App
  /// Store, which may ask for a sign-in. True when Pro is unlocked.
  Future<bool> restoreFromStore() async {
    _restoreAsked = true;
    final store = ref.read(proStoreProvider);
    await store.restore();
    if (await _unlockOwned()) return true;
    await store.sync();
    await store.restore();
    // It can come late, here or on the purchase stream. Later still, the
    // stream unlocks Pro all the same.
    for (var waited = Duration.zero;
        !await _unlockOwned() && waited < restoreWait;
        waited += const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    return state;
  }
}

/// Tests set the time.
@visibleForTesting
DateTime Function() proCheckClock = DateTime.now;

class StoreUnreachable implements Exception {
  const StoreUnreachable();
}

/// A purchase of Pro waits for someone's approval (Ask to Buy). It unlocks by
/// itself when that comes, also at a later launch. A "no" is never told, so
/// buying stays possible meanwhile, and the wait ends by itself after
/// [askToBuyLasts]. Kept in prefs: whoever asked may close the app.
class ProWaitingNotifier extends Notifier<bool> {
  @override
  bool build() {
    final asked = ref.read(sharedPrefsProvider).getInt(_askedKey);
    if (asked == null) return false;
    final age = clock().difference(DateTime.fromMillisecondsSinceEpoch(asked));
    // Not from the future either: the clock was wrong.
    return !age.isNegative && age < askToBuyLasts;
  }

  void set(bool waiting) {
    final prefs = ref.read(sharedPrefsProvider);
    if (waiting) {
      prefs.setInt(_askedKey, clock().millisecondsSinceEpoch);
    } else {
      prefs.remove(_askedKey);
    }
    state = waiting;
  }

  static const _askedKey = 'pro_asked_to_buy_at';

  /// Tests set the time.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;
}

/// Apple: when a parent doesn't approve within 24 hours, the child has to ask
/// again (support.apple.com/en-us/105055).
const askToBuyLasts = Duration(hours: 24);

final proWaitingProvider =
    // autoDispose: each time the Pro page opens it looks at the time again.
    NotifierProvider.autoDispose<ProWaitingNotifier, bool>(
        ProWaitingNotifier.new);

final proProvider = NotifierProvider<ProNotifier, bool>(ProNotifier.new);
