import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../config/cloud_keys.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../services/device_lock.dart';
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

/// What Pro unlocks, in the order both looks and the App Store description
/// (`fastlane/metadata/en-US/description.txt`) list it.
enum ProFeature { zoom, downloads, locks, private, widgets, curl, servers, stats }

/// One name per feature, in the app and on the App Store
/// (`test/pro_names_test.dart` compares the two).
String proFeatureName(ProFeature feature) => switch (feature) {
  ProFeature.zoom => 'Guided zoom',
  ProFeature.downloads => 'Offline downloads',
  ProFeature.locks => 'Locked series',
  ProFeature.private => 'Private reading',
  ProFeature.widgets => 'Home Screen and Lock Screen widgets',
  ProFeature.curl => 'Page curl',
  ProFeature.servers => cloudTypes.isEmpty
      ? 'More than one server'
      : 'More than one server or cloud drive',
  ProFeature.stats => 'Reading stats',
};

/// What Pro unlocks on this device.
List<ProFeature> get proFeatures => [
  for (final f in ProFeature.values)
    if (switch (f) {
      ProFeature.locks || ProFeature.private => canLockSeries,
      ProFeature.widgets => hasWidgets,
      _ => true,
    })
      f,
];

IconData _icon(ProFeature feature) => switch (feature) {
  ProFeature.zoom => Icons.center_focus_strong_outlined,
  ProFeature.downloads => Icons.download_for_offline_outlined,
  ProFeature.locks => Icons.lock_outline,
  ProFeature.private => Icons.visibility_off_outlined,
  ProFeature.widgets => Icons.widgets_outlined,
  ProFeature.curl => Icons.menu_book_outlined,
  ProFeature.servers => Icons.dns_outlined,
  ProFeature.stats => Icons.insights_outlined,
};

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
/// The last free one opens the paywall right after it starts; the others
/// say how many are left.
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
    case FreeDownload.last:
      showProSheet(context,
          feature: ProFeature.downloads,
          reason: 'That was your last free download. Pro downloads as many as you like.');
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
Future<void> showProSheet(BuildContext context,
        {String? reason, ProFeature? feature, bool useRootNavigator = false, bool buyNow = false}) =>
    lookOn(context)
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
            for (final f in proFeatures)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(_icon(f), color: accent),
                // Android has no on-device panel model yet: panels need a
                // Gutter server.
                title: Text(f == ProFeature.zoom
                    ? '${proFeatureName(f)}: ${onDevicePanels ? 'panels and spreads' : 'spreads, and panels on LCS'}'
                    : proFeatureName(f)),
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
          ],
        ),
      ),
    );
  }
}
