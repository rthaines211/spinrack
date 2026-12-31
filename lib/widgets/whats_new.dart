import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/shop_colors.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/whats_new.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// The last version of LCS whose news this Mac has had.
const whatsNewSeenPref = 'mac_whats_new_seen';

/// What this version brought; empty in one without notes.
final whatsNewProvider =
    FutureProvider<List<String>>((ref) => readWhatsNew(whatsNewFile()));

/// Shows what's new once, the first time LCS opens after an update. Someone new
/// to LCS isn't told: to them all of it is new.
class WhatsNewOnce extends ConsumerStatefulWidget {
  final Widget child;
  const WhatsNewOnce({super.key, required this.child});

  @override
  ConsumerState<WhatsNewOnce> createState() => _WhatsNewOnceState();
}

class _WhatsNewOnceState extends ConsumerState<WhatsNewOnce> {
  bool _asked = false;

  Future<void> _look({required bool tell}) async {
    try {
      final prefs = ref.read(sharedPrefsProvider);
      final version = (await PackageInfo.fromPlatform()).version;
      final seen = prefs.getString(whatsNewSeenPref);
      if (seen != null && !isNewerVersion(version, seen)) return;
      if (!mounted) return;
      final news =
          tell ? await ref.read(whatsNewProvider.future) : const <String>[];
      // Before it shows, so that quitting with it open doesn't bring it back.
      await prefs.setString(whatsNewSeenPref, version);
      if (news.isEmpty || !mounted) return;
      await showWhatsNew(context, news, version);
    } catch (e) {
      debugPrint("what's new: $e");
    }
  }

  @override
  Widget build(BuildContext context) {
    // Until the first status nobody knows whether this is a first run.
    final firstRun = ref.watch(macFirstRunProvider);
    if (!_asked &&
        firstRun != null &&
        ref.watch(macServerProvider.select((s) => s != null))) {
      _asked = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => mounted ? _look(tell: !firstRun) : null);
    }
    return widget.child;
  }
}

/// [news] on a panel of its own.
Future<void> showWhatsNew(
        BuildContext context, List<String> news, String version) =>
    showShopPanel<void>(context,
        width: 460, child: _WhatsNew(news: news, version: version));

class _WhatsNew extends ConsumerWidget {
  final List<String> news;
  final String version;
  const _WhatsNew({required this.news, required this.version});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final text = TextStyle(fontSize: 14, height: 1.4, color: c.tx);
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading("What's new in LCS $version", size: 20),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(children: [
                for (final line in news)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ExcludeSemantics(child: Text('•  ', style: text)),
                          Expanded(child: Text(line, style: text)),
                        ]),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close',
                primary: true, onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
