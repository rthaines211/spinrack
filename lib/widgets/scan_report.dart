import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../models/scan_status.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

String _issues(int n, [String kind = '']) =>
    n == 1 ? '1 ${kind}issue' : '$n ${kind}issues';

/// What the last scan changed: "The last scan found 3 new issues."
String scanFoundLine(ScanFound f) {
  final added = [
    if (f.newSeries > 0) '${f.newSeries} new series',
    if (f.newIssues > 0) _issues(f.newIssues, 'new '),
  ].join(' and ');
  final gone = [
    if (f.removedSeries > 0) '${f.removedSeries} series',
    if (f.removedIssues > 0) _issues(f.removedIssues),
  ].join(' and ');
  return [
    if (added.isNotEmpty)
      'The last scan found $added.'
    else
      'The last scan found nothing new.',
    if (gone.isNotEmpty) '$gone left the library.',
  ].join(' ');
}

/// What a scan of one series found.
String seriesScanLine(SeriesScan s, String name) {
  if (s.failed) return "Couldn't scan $name. Is its drive connected?";
  if (s.gone) return "$name isn't in the library any more.";
  final parts = [
    if (s.newIssues > 0) '${_issues(s.newIssues, 'new ')} in $name.',
    if (s.removedIssues > 0) '${_issues(s.removedIssues)} left $name.',
    if (s.stillCopying > 0)
      s.stillCopying == 1
          ? '1 comic is still being copied, and comes in by itself.'
          : '${s.stillCopying} comics are still being copied, and come in by '
              'themselves.',
  ];
  return parts.isEmpty ? 'Nothing new in $name.' : parts.join(' ');
}

/// Has the server scan one series, waits for it, and says what it found.
/// [container] and the messenger outlive the cover that was right-clicked.
Future<void> rescanSeries(
    BuildContext context, ProviderContainer container, String id, String name,
    {Duration every = const Duration(seconds: 1)}) async {
  final messenger = ScaffoldMessenger.of(context);
  void say(String text, {bool bad = false, bool waits = false}) {
    if (!messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
          backgroundColor: bad ? ShopColors.danger : null,
          duration: waits ? const Duration(hours: 1) : const Duration(seconds: 4),
          content: Text(text,
              style: bad ? const TextStyle(color: Colors.white) : null)));
  }

  try {
    final api = container.read(apiClientProvider);
    await api.rescanSeries(id);
    say('Scanning $name…', waits: true);
    var misses = 0;
    while (true) {
      await Future<void>.delayed(every);
      final SeriesScan? scan;
      try {
        scan = (await api.getScanStatus()).seriesScan;
        misses = 0;
      } catch (_) {
        if (++misses > 5) rethrow;
        continue;
      }
      // Another series' scan, or none after a restart: this one's is lost.
      if (scan == null || scan.seriesId != id) {
        return say("Couldn't tell what is new in $name.", bad: true);
      }
      if (scan.running) continue;
      await container.read(syncEngineProvider)?.sync();
      container.invalidate(macScanProvider);
      return say(seriesScanLine(scan, name), bad: scan.failed);
    }
  } on ApiException catch (e) {
    say(
        e.statusCode == 409
            ? "LCS is scanning already. Try again when it's done."
            : apiErrorText(e),
        bad: true);
  } catch (e) {
    say(apiErrorText(e), bad: true);
  }
}

/// How many folders are named under "Needs attention" before the rest is a number.
const maxSkippedShown = 3;

/// A folder the last scan couldn't read, with the server's reason.
class SkippedFolderRow extends ConsumerWidget {
  final SkippedFolder folder;

  /// Its comics are in a cloud, not on this Mac.
  final bool inCloud;
  const SkippedFolderRow(this.folder, {super.key, this.inCloud = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sc = context.scheme;
    return Row(children: [
      Icon(inCloud ? Icons.cloud_outlined : Icons.warning_amber_rounded,
          size: 18, color: sc.dark ? AppTheme.amber : const Color(0xFF8A5A00)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
                inCloud
                    ? "Comics in ${folder.path} aren't on this Mac"
                    : 'The last scan skipped ${folder.path}',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: sc.tx)),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(folder.text,
                  style: TextStyle(fontSize: 12, color: sc.t2)),
            ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      ShopButton('Show in Finder',
          onPressed: () =>
              ref.read(macServerClientProvider).revealInFinder(folder.path)),
    ]);
  }
}

/// Says why the comic or folder at [path] isn't in the library.
Future<void> showWhyNotListed(BuildContext context, String path) =>
    showShopPanel<void>(context, width: 460, child: _WhyNotListed(path));

/// Asks for a comic or a folder first.
Future<void> askWhyNotListed(BuildContext context, WidgetRef ref) async {
  final path = await ref.read(macServerClientProvider).chooseComic();
  if (path != null && context.mounted) await showWhyNotListed(context, path);
}

class _WhyNotListed extends ConsumerStatefulWidget {
  final String path;
  const _WhyNotListed(this.path);

  @override
  ConsumerState<_WhyNotListed> createState() => _WhyNotListedState();
}

class _WhyNotListedState extends ConsumerState<_WhyNotListed> {
  late final Future<NotListed> _answer =
      ref.read(apiClientProvider).whyNotListed(widget.path);

  void _openSeries(String id) {
    Navigator.pop(context);
    showSeries(ref);
    ref.read(desktopSeriesProvider.notifier).open(id);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return Padding(
      padding: const EdgeInsets.all(22),
      child: FutureBuilder(
        future: _answer,
        builder: (context, snap) {
          final a = snap.data;
          final series = a?.seriesId ?? '';
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShopHeading(widget.path.split('/').last, size: 20),
              const SizedBox(height: 10),
              Semantics(
                liveRegion: true,
                child: Text(
                    snap.hasError
                        ? "The server didn't answer. Try again."
                        : a?.text ?? 'Looking…',
                    style: TextStyle(fontSize: 14, height: 1.35, color: c.tx)),
              ),
              const SizedBox(height: 10),
              SelectableText(widget.path,
                  style: TextStyle(fontSize: 12, color: c.t2)),
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (series.isNotEmpty)
                    ShopButton('Open Series',
                        onPressed: () => _openSeries(series)),
                  ShopButton('Show in Finder',
                      onPressed: () => ref
                          .read(macServerClientProvider)
                          .revealInFinder(widget.path)),
                  ShopButton('Close', onPressed: () => Navigator.pop(context)),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
