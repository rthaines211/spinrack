import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../services/device_lock.dart';
import '../services/pro_store.dart' show canRedeemCode;
import '../services/review_prompt.dart';
import '../providers/new_look_provider.dart';
import '../services/widgets/widget_store.dart' show hasWidgets;
import 'guided_zoom_preview.dart';
import 'look_parts.dart' show LookTag;
import 'look_pro.dart';
import 'look_theme.dart';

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

/// What Pro unlocks, in the order its page lists them.
enum ProFeature { zoom, locks, private, widgets, downloads, stats, curl, servers }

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

/// True when Pro is unlocked; otherwise opens the paywall and waits for it to
/// close. Then true when Pro was unlocked there, so that whoever asked goes on
/// with what was tapped. Never true once [context] is gone.
Future<bool> requirePro(BuildContext context, WidgetRef ref,
    {required String reason, ProFeature? feature}) async {
  if (ref.read(proProvider)) return true;
  final pro = await showProSheet(context, reason: reason, feature: feature);
  return pro && context.mounted;
}

/// Ask to Buy: the purchase is with a parent now.
const proWaiting =
    'Waiting for approval. Pro then unlocks by itself.';

const freeDownloadsUsed =
    'Your $freeDownloads free downloads are used. Downloads are part of Pro.';

/// Downloads without Pro: [freeDownloads] are free, then the paywall. True
/// when the download of [keys] (source id + comic id each) may go ahead.
/// The last free one opens the paywall right after it starts; the others
/// say how many are left. Pro bought on a paywall that stopped a download
/// lets it go ahead.
Future<bool> requireProDownloads(
    BuildContext context, WidgetRef ref, Iterable<String> keys) async {
  if (ref.read(proProvider)) return true;
  final prefs = ref.read(sharedPrefsProvider);
  final left = freeDownloadsLeft(prefs);
  switch (useFreeDownloads(prefs, keys)) {
    case FreeDownload.over:
      return requirePro(context, ref,
          feature: ProFeature.downloads,
          reason: left == 0
              ? freeDownloadsUsed
              // More than [left] (1 or more), so always plural "issues".
              : 'This download has ${keys.length} issues, and you have $left '
                  'free download${left == 1 ? '' : 's'} left. Get Pro to '
                  'download them all, or download issues one at a time from '
                  'the list.');
    case FreeDownload.last:
      // The download doesn't wait for this one.
      unawaited(showProSheet(context,
          feature: ProFeature.downloads,
          reason: 'That was your last free download. Pro downloads as many as you like.'));
      return true;
    case FreeDownload.allowed:
      final now = freeDownloadsLeft(prefs);
      if (now < left) {
        // Replace, not queue: quick taps should read the current count.
        ScaffoldMessenger.maybeOf(context)
          ?..removeCurrentSnackBar()
          ..showSnackBar(SnackBar(
          content: Text('Downloading. $now free download${now == 1 ? '' : 's'} left.'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ));
      }
      return true;
  }
}

/// Finished issues before the general Pro offer: one after the first rating
/// ask, so the two don't land on the same issue.
const finishOfferAfter = 3;

const _finishOfferKey = 'pro_offer_after_finish_shown';

/// Once, without Pro: true on a finished-issue exit from the 3rd finish on,
/// when the rating prompt didn't just show. Marks the offer as shown.
bool takeFinishOffer(SharedPreferences prefs, {required bool pro}) {
  if (!isStore || pro) return false;
  if (prefs.getBool(_finishOfferKey) ?? false) return false;
  if (ReviewPrompt.finishedCount(prefs) < finishOfferAfter) return false;
  prefs.setBool(_finishOfferKey, true);
  return true;
}

/// The Pro page. [feature], what the person was after, comes first on it.
/// Ends when it closes: true when Pro is unlocked by then.
Future<bool> showProSheet(BuildContext context,
    {String? reason, ProFeature? feature, bool useRootNavigator = false, bool buyNow = false}) async {
  // The page under it can be gone by then.
  final container = ProviderScope.containerOf(context, listen: false);
  await (lookOn(context)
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
    ));
  if (!container.read(proProvider)) return false;
  await _inFront();
  return true;
}

/// Waits while something of Apple's is over the app. Its "You're all set" can
/// come after the purchase does, and Face ID can't ask under it.
Future<void> _inFront() async {
  final state = WidgetsBinding.instance.lifecycleState;
  if (state == null || state == AppLifecycleState.resumed) return;
  final front = Completer<void>();
  final life = AppLifecycleListener(onResume: () {
    if (!front.isCompleted) front.complete();
  });
  await front.future;
  life.dispose();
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

  /// A purchase or a restore is on its way: a second tap waits for it.
  bool _busy = false;

  /// Not [_busy]: should Apple's sheet never report back, buying still works.
  bool _redeeming = false;

  /// The price didn't come (no connection): ask again.
  void _retry() => setState(() {
        _product = ref.read(proProvider.notifier).product;
      });

  @override
  void initState() {
    super.initState();
    if (widget.buyNow) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _buy();
      });
    }
  }

  void _say(ScaffoldMessengerState messenger, String text) =>
      messenger.showSnackBar(SnackBar(content: Text(text)));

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
    try {
      if (!await ref.read(proProvider.notifier).restoreFromStore()) {
        _say(messenger, 'No purchase to restore.');
      }
    } catch (_) {
      // No connection, or the sign-in was closed.
      _say(messenger, "Couldn't check with $storeName. Try again.");
    } finally {
      _busy = false;
    }
  }

  Future<void> _redeem() async {
    if (_redeeming) return;
    _redeeming = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(proProvider.notifier).redeemCode();
      // Nothing to say without an unlock: the sheet itself says when a code
      // is wrong, and StoreKit doesn't tell that from closing it.
    } catch (_) {
      _say(messenger,
          "Couldn't open the page for codes. Check your connection and try again.");
    } finally {
      _redeeming = false;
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
        onBuy: _buy,
        onRetry: _retry,
        onRestore: _restore,
        onRedeem: canRedeemCode ? _redeem : null,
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
            if (canRedeemCode && !ref.watch(proProvider))
              TextButton(
                onPressed: _redeem,
                child: const Text('Redeem a code'),
              ),
          ],
        ),
      ),
    );
  }
}
