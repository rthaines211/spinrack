import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../app.dart' show navigatorKey;
import '../config/scheme.dart';
import '../providers/cache_providers.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../screens/reader_screen.dart';
import '../services/mac_server.dart';
import '../services/opened_comic.dart';
import 'cover_flight_route.dart';
import 'shop_dialog.dart';

/// Opens the comic file at [path] in the reader: someone double-clicked it, or
/// dropped it on LCS. One that is in the library opens there, at its page. Any
/// other needs no folder and no server.
Future<void> openComicFile(WidgetRef ref, String path) async {
  // Until then this Mac's own source may not be the active one, and its id is
  // where the pages go.
  for (var i = 0; ref.read(macServerProvider) == null && i < 50; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    if (!ref.context.mounted) return;
  }
  navigatorKey.currentState?.popUntil((r) => r.isFirst);
  final listed = await _inLibrary(ref, path);
  if (!ref.context.mounted) return;
  final nav = navigatorKey.currentState;
  if (nav == null || !nav.mounted) return;
  if (listed != null) {
    await nav.push(readerRoute<void>(nav.context,
        comicId: listed.id,
        builder: (_) => ReaderScreen(
            comicId: listed.id,
            comicPath: p.basename(path),
            seriesId: listed.seriesId,
            initialPage: listed.page)));
    return;
  }

  final id = openedComicId(path);
  final source = ref.read(activeSourceProvider).id;
  final docs = await ref.read(docsDirProvider.future);
  final dir = p.join(docs, 'downloads', source, id);
  openedNow.add(id);
  discardOpenedComic(dir); // from a time LCS didn't end well
  try {
    if (!nav.mounted) return;
    final mac = ref.read(macServerClientProvider);
    final opened = await showShopDialog<Object>(nav.context,
        builder: (_) => _Opening(mac: mac, path: path, dir: dir));
    if (opened != true) {
      discardOpenedComic(dir);
      if (opened is String && nav.mounted) {
        await tellShop(nav.context,
            title: "LCS can't open ${p.basename(path)}", body: opened);
      }
      return;
    }
    if (!nav.mounted) return;
    await nav.push(readerRoute<void>(nav.context,
        comicId: id,
        builder: (_) => ReaderScreen(
            comicId: id, comicPath: p.basename(path), private: true)));
  } finally {
    openedNow.remove(id);
    discardOpenedComic(dir);
  }
}

Future<({String id, String? seriesId, int page})?> _inLibrary(
    WidgetRef ref, String path) async {
  if (!ref.read(macServerUpProvider)) return null;
  try {
    final why = await ref
        .read(apiClientProvider)
        .whyNotListed(path)
        .timeout(const Duration(seconds: 5));
    final id = why.comicId;
    if (!why.listed || id == null) return null;
    final place = await ref.read(mirrorDbProvider).progressForComic(id);
    final read = place != null && place.currentPage >= place.totalPages;
    return (
      id: id,
      seriesId: why.seriesId,
      page: place == null || read ? 0 : place.currentPage
    );
  } catch (e) {
    debugPrint('not looked up in the library: $e');
    return null; // it opens by itself
  }
}

/// Up while the helper unpacks. Closes with true, with the reason when it
/// can't, or with nothing on Cancel.
class _Opening extends StatefulWidget {
  final MacServer mac;
  final String path, dir;
  const _Opening({required this.mac, required this.path, required this.dir});

  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  late final StreamSubscription<double> _progress;
  double? _done;
  bool _over = false;

  @override
  void initState() {
    super.initState();
    _progress =
        widget.mac.unpacked.listen((v) => setState(() => _done = v));
    _unpack();
  }

  Future<void> _unpack() async {
    Object result;
    try {
      final pages = p.join(widget.dir, 'pages');
      await Directory(pages).create(recursive: true);
      keepOpenedComic(
          widget.dir, await widget.mac.unpackComic(widget.path, pages));
      result = true;
    } on PlatformException catch (e) {
      result = e.message ?? 'Try again.';
    } catch (e) {
      debugPrint('comic not opened: $e');
      result = 'Try again.';
    }
    if (!mounted) return;
    _over = true;
    Navigator.pop(context, result);
  }

  @override
  void dispose() {
    _progress.cancel();
    if (!_over) widget.mac.stopUnpacking().ignore();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.scheme.s1,
        title: Text('Opening ${p.basename(widget.path)}…',
            maxLines: 2, overflow: TextOverflow.ellipsis),
        content: SizedBox(
            width: 320, child: LinearProgressIndicator(value: _done)),
        actions: [
          TextButton(
              autofocus: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
        ],
      );
}
