import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../config/string_utils.dart';
import '../models/scan_status.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// The check of every page, asked for again and again while it is on. Null while
/// the server isn't running, and from an LCS that can't check.
class PageCheckNotifier extends Notifier<PageCheck?> {
  static const every = Duration(seconds: 3);
  Timer? _timer;
  int _asked = 0;

  @override
  PageCheck? build() {
    final running =
        ref.watch(macServerProvider.select((s) => s?.state == 'running'));
    ref.watch(apiClientProvider);
    final mine = ++_asked;
    ref.onDispose(() {
      _asked++;
      _timer?.cancel();
    });
    if (running) {
      Future.microtask(() {
        if (mine == _asked) _ask();
      });
    }
    return null;
  }

  /// [method] is as for [ApiClient.pageCheck]. False when it failed.
  Future<bool> _ask([String method = 'GET']) async {
    _timer?.cancel();
    final mine = ++_asked;
    final was = state;
    PageCheck? now;
    var ok = true;
    try {
      now = await ref.read(apiClientProvider).pageCheck(method);
    } catch (_) {
      ok = false;
      now = was; // busy, or an older LCS
    }
    if (mine != _asked) return ok; // asked again meanwhile, or left
    state = now;
    if (was?.isOn == true && now?.isOn == false) {
      ref.invalidate(macScanProvider); // what it found
    }
    if (now?.isOn ?? false) _timer = Timer(every, _ask);
    return ok;
  }

  Future<bool> start() => _ask('POST');
  Future<bool> stop() => _ask('DELETE');
}

final pageCheckProvider =
    NotifierProvider.autoDispose<PageCheckNotifier, PageCheck?>(
        PageCheckNotifier.new);

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', //
  'July', 'August', 'September', 'October', 'November', 'December',
];

String _comics(int n) => n == 1 ? '1 comic' : '${thousands(n)} comics';

/// How the check goes, or went; null when there is nothing to say.
String? pageCheckLine(PageCheck c) {
  final far = '${thousands(c.checked)} of ${_comics(c.total)}';
  switch (c.state) {
    case 'running':
      return 'Checking every page: $far.';
    case 'waiting':
      return switch (c.waitingFor) {
        'scan' => 'The page check goes on after the scan: $far.',
        'quiet_hours' => 'The page check goes on after the quiet hours: $far.',
        _ => 'The page check goes on when nobody is reading: $far.',
      };
    case 'stopped':
      return 'The page check stopped at $far.';
    case 'done':
      final at = c.finishedAt?.toLocal();
      return [
        if (at == null)
          'Every page was checked.'
        else
          'Every page was checked on ${_months[at.month - 1]} ${at.day}.',
        if (c.skipped == 1)
          "1 comic wasn't: it is new, or couldn't be read then."
        else if (c.skipped > 1)
          "${c.skipped} comics weren't: they are new, or couldn't be read then.",
      ].join(' ');
  }
  return null;
}

/// How a check of every page goes, with a way to stop it or go on.
class PageCheckLine extends ConsumerWidget {
  const PageCheckLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(pageCheckProvider);
    final line = check == null ? null : pageCheckLine(check);
    if (line == null) return const SizedBox.shrink();
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(line, style: TextStyle(fontSize: 12, color: c.t2)),
          if (check!.isOn)
            ShopLink('Stop Checking',
                tooltip: 'Stop the page check. It can go on later.',
                onTap: () => _tell(
                    context, ref.read(pageCheckProvider.notifier).stop())),
        ],
      ),
    );
  }
}

/// The link that starts a check, or goes on with one.
class StartPageCheck extends ConsumerWidget {
  const StartPageCheck({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(pageCheckProvider);
    if (check == null || check.isOn) return const SizedBox.shrink();
    final goOn = check.state == 'stopped';
    return ShopLink(
      goOn ? 'Continue the Page Check' : 'Check Every Page…',
      tooltip: 'Find comics with damaged pages',
      onTap: () async {
        final notifier = ref.read(pageCheckProvider.notifier);
        if (!goOn &&
            !await confirmShop(context,
                title: 'Check every page?',
                body: 'LCS reads all your comics to the end and lists the '
                    'ones with damaged pages. That can take hours. Your '
                    'files are only read, reading comes first, and you can '
                    'stop it at any time.',
                action: 'Check')) {
          return;
        }
        if (context.mounted) await _tell(context, notifier.start());
      },
    );
  }
}

Future<void> _tell(BuildContext context, Future<bool> asked) async {
  final messenger = ScaffoldMessenger.of(context);
  if (await asked || !messenger.mounted) return;
  messenger.showSnackBar(const SnackBar(
      content: Text("LCS didn't answer. Try again in a moment.")));
}
