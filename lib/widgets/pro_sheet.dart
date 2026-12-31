import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../providers/connectivity_provider.dart';
import '../services/device_lock.dart';
import '../services/pro_offers.dart';
import '../providers/new_look_provider.dart';
import '../services/widgets/widget_store.dart' show hasWidgets;
import '../providers/stats_provider.dart';
import 'guided_zoom_preview.dart';
import 'look_parts.dart' show LookTag;
import 'look_pro.dart';
import 'look_theme.dart';

export '../services/pro_offers.dart' show ProFeature;

/// The picture shows panel by panel, which needs the on-device panel model
/// (Gutter servers aside); Android has none yet.
bool get _showsZoom => onDevicePanels;

List<(IconData, String)> get _features => [
  (Icons.download_for_offline_outlined, 'Offline downloads'),
  // Android has no on-device panel model yet: panels need a Gutter server.
  (Icons.center_focus_strong_outlined, onDevicePanels
      ? 'Guided zoom: panels and spreads'
      : 'Guided zoom: spreads, and panels on LCS'),
  (Icons.menu_book_outlined, 'Page curl'),
  (Icons.dns_outlined, 'More than one server'),
  (Icons.insights_outlined, 'Reading stats'),
  if (canLockSeries)
    (Icons.lock_outline, 'Locked series and private reading'),
  if (hasWidgets) (Icons.widgets_outlined, 'Home and Lock Screen widgets'),
];

/// "Pro" beside what a tap would sell, so that the Pro page is no surprise.
/// Nothing once Pro is unlocked.
class ProTag extends ConsumerWidget {
  /// Longer where only one of the choices is Pro ("Curl is Pro").
  final String text;
  const ProTag({super.key, this.text = 'Pro'});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(proProvider) ? const SizedBox.shrink() : LookTag(text);
}

/// True when Pro is unlocked; otherwise opens the paywall and returns false.
bool requirePro(BuildContext context, WidgetRef ref,
    {required String reason, ProFeature? feature}) {
  if (ref.read(proProvider)) return true;
  showProSheet(context, reason: reason, feature: feature);
  return false;
}

/// Ask to Buy: the purchase is with a parent now.
const proWaiting =
    'Waiting for approval. Pro then unlocks by itself.';

const freeDownloadsUsed =
    'Your $freeDownloads free downloads are used. Downloads are part of Pro.';

/// Downloads without Pro: [freeDownloads] are free, then the paywall. True
/// when the download of [keys] (source id + comic id each) may go ahead.
/// The last free one opens the paywall right after it starts, unless an offer
/// was seen lately ([mayOffer]); the others say how many are left.
bool requireProDownloads(
    BuildContext context, WidgetRef ref, Iterable<String> keys) {
  if (ref.read(proProvider)) return true;
  final prefs = ref.read(sharedPrefsProvider);
  final left = freeDownloadsLeft(prefs);
  switch (useFreeDownloads(prefs, keys)) {
    case FreeDownload.over:
      showProSheet(context,
          feature: ProFeature.downloads,
          reason: left == 0
              ? freeDownloadsUsed
              // More than [left] (1 or more), so always plural "issues".
              : 'This download has ${keys.length} issues, and you have $left '
                  'free download${left == 1 ? '' : 's'} left. Get Pro to '
                  'download them all, or download issues one at a time from '
                  'the list.');
      return false;
    case FreeDownload.last when mayOffer(prefs):
      showProSheet(context,
          offered: true,
          feature: ProFeature.downloads,
          reason: 'That was your last free download. Pro downloads as many as you like.');
      return true;
    case FreeDownload.last || FreeDownload.allowed:
      final now = freeDownloadsLeft(prefs);
      fetchPriceEarly(ref);
      if (now < left) {
        // Replace, not queue: quick taps should read the current count.
        ScaffoldMessenger.maybeOf(context)
          ?..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(
          content: Text(now == 0
              ? 'Downloading. That was your last free download.'
              : 'Downloading. $now free download${now == 1 ? '' : 's'} left.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ));
      }
      return true;
  }
}

/// Asks for the price now when the next Pro offer is near: a free try that is
/// nearly over, or one finished issue to go to the general offer.
void fetchPriceEarly(WidgetRef ref) {
  if (!isStore || ref.read(proProvider)) return;
  final prefs = ref.read(sharedPrefsProvider);
  if (trialNearlyOver(prefs) || finishOfferNear(prefs)) {
    ref.read(proProvider.notifier).fetchPriceEarly();
  }
}

/// Offers Pro on the way out of a finished comic, from the app's own
/// navigator ([host]): the Pro page, or a note that leads to it. It names the
/// feature that fits what the person does.
Future<void> showFinishOffer(BuildContext host, FinishOffer offer,
    {required int finished}) async {
  final container = ProviderScope.containerOf(host, listen: false);
  final prefs = container.read(sharedPrefsProvider);
  final feature = finishFeature(prefs, offer,
      server: !container.read(isLocalSourceProvider),
      days: await _readingDays(container),
      zoomOffered: zoomTrialOffered(prefs));
  if (!host.mounted) return;
  final reason =
      "You've finished $finished comics in $appName. ${proLine(feature)}";
  Future<void> open() => showProSheet(host,
      useRootNavigator: true, reason: reason, feature: feature, offered: true);
  if (offer == FinishOffer.page) return open();
  ScaffoldMessenger.maybeOf(host)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(reason),
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 8),
      persist: false,
      action: SnackBarAction(
          label: 'See Pro',
          onPressed: () {
            if (host.mounted) open();
          }),
    ));
}

/// On how many of the last seven days something was read; 0 when a server
/// doesn't say in time.
Future<int> _readingDays(ProviderContainer container) async {
  final sub = container.listen(recentSessionsProvider.future, (_, _) {});
  try {
    final sessions = await sub.read().timeout(const Duration(seconds: 1));
    final now = DateTime.now();
    final since = DateTime(now.year, now.month, now.day - 6);
    return {
      for (final s in sessions)
        if (s.startedAt.toLocal() case final d when !d.isBefore(since))
          (d.year, d.month, d.day),
    }.length;
  } catch (_) {
    return 0;
  } finally {
    sub.close();
  }
}

/// Offline with nothing on the device: what downloads are for, while it can be
/// felt. Null with Pro, or where nothing can be downloaded.
String? takeAlong(WidgetRef ref) {
  if (ref.watch(proProvider) ||
      ref.watch(connectivityProvider) ||
      ref.watch(isLocalSourceProvider)) {
    return null;
  }
  final left = freeDownloadsLeft(ref.watch(sharedPrefsProvider));
  return "Your server is out of reach. Next time you're connected, download "
      'comics from a series page and they open anywhere. '
      '${left == 0 ? '' : left == 1 ? 'One more is free. ' : 'Your '
          '${left == freeDownloads ? 'first' : 'next'} $left are free. '}'
      'Pro downloads as many as you like.';
}

/// The Pro page. [feature], what the person was after, comes first on it.
/// [offered]: the app opened it by itself, so ask [mayOffer] first.
Future<void> showProSheet(BuildContext context,
    {String? reason,
    ProFeature? feature,
    bool useRootNavigator = false,
    bool buyNow = false,
    bool offered = false}) {
  final container = ProviderScope.containerOf(context, listen: false);
  if (isStore && !container.read(proProvider)) {
    final prefs = container.read(sharedPrefsProvider);
    offerSeen(prefs);
    if (!offered && feature != null) noteWanted(prefs, feature);
  }
  return lookOn(context)
        ? Navigator.of(context, rootNavigator: useRootNavigator)
            .push(MaterialPageRoute<void>(
            fullscreenDialog: true,
            settings: const RouteSettings(name: '/pro'),
            builder: (_) => ProSheet(reason: reason, feature: feature, buyNow: buyNow),
          ))
        : showModalBottomSheet<void>(
      context: context,
      useRootNavigator: useRootNavigator,
      isScrollControlled: true,
      backgroundColor: context.scheme.s2,
      builder: (_) => ProSheet(reason: reason, feature: feature, buyNow: buyNow),
    );
}

_ProSheetState? _openPage;

/// Buys on the Pro page that is already open, so a purchase started on the App
/// Store doesn't put a second page over it. False when none is.
bool buyOnOpenProPage() {
  final page = _openPage;
  if (page == null || !page.mounted) return false;
  // On its way out: it can't say how the purchase went.
  if (!(ModalRoute.of(page.context)?.isActive ?? false)) return false;
  if (!page.ref.read(proProvider)) page._buy();
  return true;
}

/// The one-time Pro unlock: features, price, Buy and Restore Purchases.
/// Closes itself once Pro unlocks.
class ProSheet extends ConsumerStatefulWidget {
  final String? reason;
  final ProFeature? feature;

  /// Starts the purchase as the sheet opens (one begun on the App Store).
  final bool buyNow;
  const ProSheet({super.key, this.reason, this.feature, this.buyNow = false});

  @override
  ConsumerState<ProSheet> createState() => _ProSheetState();
}

class _ProSheetState extends ConsumerState<ProSheet> {
  late Future<ProductDetails?> _product =
      ref.read(proProvider.notifier).product;

  /// The price from before the page opened, shown until [_product] answers.
  late final ProductDetails? _known =
      ref.read(proProvider.notifier).knownProduct;

  /// A purchase or a restore is on its way: a second tap waits for it.
  bool _busy = false;

  /// The price didn't come (no connection): ask again.
  void _retry() => setState(() {
        _product = ref.read(proProvider.notifier).product;
      });

  @override
  void initState() {
    super.initState();
    _openPage = this;
    if (widget.buyNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _buy();
      });
    }
  }

  @override
  void dispose() {
    if (identical(_openPage, this)) _openPage = null;
    super.dispose();
  }

  /// In place of the last word, not after it.
  void _say(ScaffoldMessengerState messenger, String text,
          {Duration duration = const Duration(seconds: 4)}) =>
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text), duration: duration));

  Future<void> _buy() async {
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(proProvider.notifier).buy();
    } on StoreUnreachable {
      _say(messenger,
          "Couldn't reach $storeName. Check your connection and try again.");
    } catch (_) {
      _say(messenger, "Couldn't start the purchase. Try Restore Purchases.");
    } finally {
      _busy = false;
    }
  }

  Future<void> _restore() async {
    if (_busy) return;
    _busy = true;
    // The sheet may close (unlocked) before this ends.
    final messenger = ScaffoldMessenger.of(context);
    // Until there is an answer: Apple may ask for a sign-in meanwhile.
    _say(messenger, 'Checking your purchases…',
        duration: const Duration(minutes: 5));
    try {
      if (!await ref.read(proProvider.notifier).restoreFromStore()) {
        _say(messenger, 'No purchase to restore.');
      } else if (!mounted) {
        // Closed meanwhile, so nothing else takes the note away.
        _say(messenger, 'SpinRack Pro is unlocked.');
      }
    } catch (_) {
      // No connection, or the sign-in was closed.
      _say(messenger, "Couldn't check with $storeName. Try again.");
    } finally {
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(proProvider, (_, pro) {
      if (!pro || !mounted) return;
      _say(ScaffoldMessenger.of(context), 'SpinRack Pro is unlocked.');
      // Already on its way out: a pop would close the page under it.
      if (ModalRoute.of(context)?.isCurrent ?? false) Navigator.of(context).pop();
    });
    if (ref.watch(newLookProvider)) {
      return LookProPage(
        reason: widget.reason,
        feature: widget.feature,
        product: _product,
        known: _known,
        onBuy: _buy,
        onRetry: _retry,
        onRestore: _restore,
      );
    }
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    return SafeArea(
      // Scrolls when large Dynamic Type makes it taller than the screen.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('SpinRack Pro', style: Theme.of(context).textTheme.titleLarge),
            if (widget.reason != null) ...[
              const SizedBox(height: 6),
              Text(widget.reason!, style: TextStyle(color: context.scheme.t2)),
            ],
            // Guided zoom is the feature people can't picture from its name.
            if (_showsZoom) ...[
              const SizedBox(height: 16),
              GuidedZoomPreview(accent: accent),
            ],
            const SizedBox(height: 16),
            for (final (icon, label) in _features)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(icon, color: accent),
                title: Text(label),
              ),
            const SizedBox(height: 8),
            Text(ref.watch(proWaitingProvider)
                    ? proWaiting
                    : 'One purchase, every future version. No subscription.',
                style: TextStyle(color: context.scheme.t2)),
            const SizedBox(height: 16),
            FutureBuilder(
              future: _product,
              initialData: _known,
              builder: (context, snap) {
                final product = snap.data;
                final pro = ref.watch(proProvider);
                final failed = product == null &&
                    snap.connectionState == ConnectionState.done;
                return FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: accent),
                  onPressed: pro
                      ? null
                      : product != null
                          ? _buy
                          : failed
                              ? _retry
                              : null,
                  child: Text(pro
                      ? 'Unlocked'
                      : product != null
                          ? 'Unlock for ${product.price}'
                          : failed
                              ? 'Try again'
                              : 'Loading…'),
                );
              },
            ),
            TextButton(
              onPressed: _restore,
              child: const Text('Restore Purchases'),
            ),
          ],
        ),
      ),
    );
  }
}
