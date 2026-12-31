import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/flavor.dart';
import '../config/platform.dart';
import '../services/local_import.dart' show sampleComicId;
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

/// Set once guided zoom was turned on for the first comic opened.
const zoomStartedKey = 'zoom_trial_started';

/// Turning this many pages with guided zoom on uses up a free issue. Fewer
/// is a peek, and costs nothing.
const zoomTrialTurns = 5;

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
/// ones read with it on. True when [comicId] is one of them, or can still
/// become one. Claims nothing: [useZoomTrial] does.
bool zoomTrialCovers(SharedPreferences prefs, String comicId) =>
    inZoomTrial(prefs, comicId) ||
    zoomTrialComics(prefs).length < zoomTrialIssues;

/// [comicId] has been read with guided zoom on ([zoomTrialTurns] pages, or to
/// its end): it is one of the free issues from now on, if there is room.
// ponytail: kept in prefs, so a reinstall gives the free issues again.
void useZoomTrial(SharedPreferences prefs, String comicId) {
  if (inZoomTrial(prefs, comicId) || !zoomTrialCovers(prefs, comicId)) return;
  _addZoomTrialComic(prefs, comicId);
}

/// Without Pro, the first issue opened starts with guided zoom on, so the
/// trial is felt, not hidden in Aa. True the one time to turn it on; false
/// from then on (the setting stays as the reader left it, so turning zoom
/// off is respected). Uses up no free issue, and the sample comic never does.
bool startZoomTrial(SharedPreferences prefs, String comicId) {
  if (_savedZoomTrial(prefs).isNotEmpty) return false;
  if (prefs.getBool(zoomSampleKey) ?? false) return false;
  if (prefs.getBool(zoomStartedKey) ?? false) return false;
  prefs.setBool(
      comicId == sampleComicId ? zoomSampleKey : zoomStartedKey, true);
  return true;
}

/// True when [comicId] is the last free guided-zoom issue: leaving it
/// finished is the moment to offer Pro.
bool isLastZoomTrialIssue(SharedPreferences prefs, String comicId) {
  final trial = zoomTrialComics(prefs);
  return trial.length >= zoomTrialIssues && trial.last == comicId;
}

/// The last line of the sample comic's end page: how many of the reader's own
/// comics guided zoom is free in. Null with Pro, or with none left.
String? zoomTrialAhead(SharedPreferences prefs, {required bool pro}) {
  final left = zoomTrialIssues - zoomTrialComics(prefs).length;
  if (pro || left <= 0) return null;
  return left == 1
      ? 'It is free in your next comic too.'
      : 'It is free in your next $left comics too.';
}

/// The note shown when guided zoom is on in a free issue.
String zoomTrialNote(SharedPreferences prefs, String comicId) {
  if (comicId == sampleComicId) {
    return 'Guided zoom is free in this sample and in $zoomTrialIssues more '
        'issues. It is part of Pro.';
  }
  final trial = zoomTrialComics(prefs);
  final at = trial.indexOf(comicId);
  final n = (at < 0 ? trial.length : at) + 1; // not used up yet: the next one
  return 'Guided zoom is free for this issue ($n of $zoomTrialIssues). '
      'It is part of Pro.';
}

const zoomTrialOver =
    'Guided zoom was free for $zoomTrialIssues issues. It is part of Pro.';

/// The paywall line when the last free issue is finished.
const zoomTrialLast =
    'That was your last free issue of guided zoom. Pro keeps it on in every comic.';

/// The zoom mode the end of the free issues turned off. Buying Pro puts it
/// back, however long after.
const zoomToRestoreKey = 'zoom_to_restore';

const _trialOfferKey = 'zoom_trial_offer_shown';

/// True the first time the zoom trial ends (the last free issue finished,
/// or else the next issue opened): show the paywall that once, a short note
/// after that.
bool takeZoomTrialOffer(SharedPreferences prefs) {
  if (prefs.getBool(_trialOfferKey) ?? false) return false;
  prefs.setBool(_trialOfferKey, true);
  return true;
}

/// True once [takeZoomTrialOffer] has been used up.
bool zoomTrialOffered(SharedPreferences prefs) =>
    prefs.getBool(_trialOfferKey) ?? false;

/// Hints, notes and offers about guided zoom keep this far apart.
const zoomWordGap = Duration(minutes: 10);
const zoomWordKey = 'zoom_word_at';

/// Enough time has gone by since the last word about guided zoom, or since the
/// Pro page. Anything nobody asked for checks this first, and waits its turn
/// without being used up. A clock set back doesn't hold it up.
bool zoomWordDue(SharedPreferences prefs) {
  final at = prefs.getInt(zoomWordKey);
  if (at == null) return true;
  final since = DateTime.now().millisecondsSinceEpoch - at;
  return since < 0 || since >= zoomWordGap.inMilliseconds;
}

/// Something about guided zoom, or the Pro page, just came up.
void markZoomWord(SharedPreferences prefs) =>
    prefs.setInt(zoomWordKey, DateTime.now().millisecondsSinceEpoch);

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

/// True once: the first time the curl trial ends.
bool takeCurlTrialOffer(SharedPreferences prefs) {
  if (prefs.getBool(_curlOfferKey) ?? false) return false;
  prefs.setBool(_curlOfferKey, true);
  return true;
}

/// The trial offer finished issue [comicId] is due, or null. Marks nothing as
/// shown: [trialExitOffer] does.
String? trialOfferDue(SharedPreferences prefs, String comicId,
    {required bool zoomOn, required bool curlOn}) {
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

final proStoreProvider = Provider<ProStore>((ref) => InAppPurchaseProStore());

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
        } else if (bought) {
          await _set(true);
        }
        ref
            .read(proWaitingProvider.notifier)
            .set(p.status == PurchaseStatus.pending);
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

  /// The Pro product (for its localized price), or null when the store
  /// can't be reached.
  Future<ProductDetails?> get product => ref.read(proStoreProvider).product();

  /// Throws [StoreUnreachable] when the store can't be reached.
  Future<void> buy() async {
    final store = ref.read(proStoreProvider);
    final p = await store.product();
    if (p == null) throw const StoreUnreachable();
    await store.buy(p);
  }

  Future<void> restore() => ref.read(proStoreProvider).restore();

  /// Restore Purchases was tapped: what the device knows first, then the App
  /// Store, which may ask for a sign-in. True when Pro is unlocked.
  Future<bool> restoreFromStore() async {
    final store = ref.read(proStoreProvider);
    await store.restore();
    // The unlock comes on the purchase stream, not from the call.
    await Future<void>.delayed(const Duration(seconds: 1));
    if (state) return true;
    await store.sync();
    await store.restore();
    await Future<void>.delayed(const Duration(seconds: 2));
    return state;
  }
}

class StoreUnreachable implements Exception {
  const StoreUnreachable();
}

/// A purchase of Pro waits for someone's approval (Ask to Buy). It unlocks by
/// itself when that comes, also at a later launch. A "no" is never told, so
/// buying stays possible meanwhile.
class ProWaitingNotifier extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool waiting) => state = waiting;
}

final proWaitingProvider =
    NotifierProvider<ProWaitingNotifier, bool>(ProWaitingNotifier.new);

final proProvider = NotifierProvider<ProNotifier, bool>(ProNotifier.new);
