import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/other_apps.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/mac_server.dart';
import 'mac_places.dart';
import 'mark_with_undo.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// A ComicRack reading list from a file, with what of it is in the library.
Future<void> openMacComicList(BuildContext context) async {
  if (_open) return;
  _open = true;
  final container = ProviderScope.containerOf(context, listen: false);
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final path =
        await container.read(macServerClientProvider).chooseFile(MacFileFor.list);
    if (path == null) return;
    final list = await container.read(apiClientProvider).readComicList(
        p.basenameWithoutExtension(path), await File(path).readAsBytes());
    if (!context.mounted) return;
    await showShopPanel<void>(context, width: 520, child: MacComicList(list));
  } catch (e) {
    debugPrint('reading list: $e');
    sayDone(
        messenger,
        switch (e) {
          PlatformException(message: final m?) => m,
          _ => otherAppsError(e),
        });
  } finally {
    _open = false;
  }
}

class MacComicList extends ConsumerStatefulWidget {
  final ComicList list;
  const MacComicList(this.list, {super.key});

  @override
  ConsumerState<MacComicList> createState() => _MacComicListState();
}

class _MacComicListState extends ConsumerState<MacComicList> {
  bool _onlyMissing = false, _copied = false;

  String _name(ListedComic b) => b.year > 0 ? '${b.title} (${b.year})' : b.title;

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final list = widget.list;
    final missing = [
      for (final b in list.books)
        if (b.state == ListedState.missing) b,
    ];
    final shown = _onlyMissing ? missing : list.books;
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading(list.name, size: 20),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
                _copied
                    ? 'The missing ones are on the clipboard.'
                    : list.books.isEmpty
                        ? 'There are no comics on this list.'
                        : 'You have ${list.have} of ${list.books.length}.',
                style: TextStyle(fontSize: 13.5, color: c.t2)),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final b = shown[i];
                final have = b.state == ListedState.have;
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: MergeSemantics(
                    child: Row(children: [
                      Icon(have ? Icons.check_rounded : Icons.remove_rounded,
                          size: 16, color: have ? c.accent : c.t2),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_name(b),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5, color: have ? c.tx : c.t2)),
                      ),
                      const SizedBox(width: 10),
                      Text(
                          switch (b.state) {
                            ListedState.have => 'In your library',
                            ListedState.missing => 'Missing',
                            ListedState.unclear => 'More than one fits',
                          },
                          style: TextStyle(fontSize: 12.5, color: c.t2)),
                    ]),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (missing.isNotEmpty && missing.length < list.books.length)
                ShopButton(_onlyMissing ? 'Show All' : 'Show Missing Only',
                    onPressed: () =>
                        setState(() => _onlyMissing = !_onlyMissing)),
              if (missing.isNotEmpty)
                ShopButton('Copy Missing', onPressed: () async {
                  await Clipboard.setData(
                      ClipboardData(text: missing.map(_name).join('\n')));
                  if (mounted) setState(() => _copied = true);
                }),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ],
          ),
        ],
      ),
    );
  }
}
