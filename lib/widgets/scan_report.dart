import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../models/scan_status.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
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

/// How many folders are named under "Needs attention" before the rest is a number.
const maxSkippedShown = 3;

/// A folder the last scan couldn't read, with the server's reason.
class SkippedFolderRow extends ConsumerWidget {
  final SkippedFolder folder;
  const SkippedFolderRow(this.folder, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sc = context.scheme;
    return Row(children: [
      Icon(Icons.warning_amber_rounded,
          size: 18, color: sc.dark ? AppTheme.amber : const Color(0xFF8A5A00)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('The last scan skipped ${folder.path}',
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
