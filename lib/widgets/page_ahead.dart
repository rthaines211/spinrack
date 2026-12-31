import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/reader_settings.dart';
import '../providers/providers.dart';
import '../providers/reader_provider.dart';
import '../providers/series_layout_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/shifted_pairs_provider.dart';
import '../providers/source_provider.dart';
import '../providers/turned_pages_provider.dart';
import '../services/clean_page_image.dart';
import '../services/page_cleanup.dart';
import '../services/spread_pairing.dart';
import '../services/turned_page_image.dart';

/// The page cleanup [s] asks for; null shows pages as they are.
PageCleanup? pageCleanupOf(ReaderSettings s) => s.cropBorders || s.sharpenPages
    ? PageCleanup(crop: s.cropBorders, sharpen: s.sharpenPages)
    : null;

/// Mac: loads the page that Read opens while its series is on screen, so the
/// comic is there at once. The images are the very ones the reader asks for.
class PageAhead extends ConsumerStatefulWidget {
  final String seriesId;

  /// The comic Read opens; null loads nothing.
  final String? comicId;
  final int page;
  final Widget child;

  const PageAhead({
    super.key,
    required this.seriesId,
    required this.comicId,
    required this.page,
    required this.child,
  });

  @override
  ConsumerState<PageAhead> createState() => _PageAheadState();
}

class _PageAheadState extends ConsumerState<PageAhead> {
  (String, int)? _got;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _look() {
    // Closing a comic drops the pages it held, so ask again when it's back.
    if (!(ModalRoute.isCurrentOf(context) ?? true)) {
      _got = null;
      _wait?.cancel();
      return;
    }
    final comic = widget.comicId;
    if (comic == null || _got == (comic, widget.page)) return;
    _got = (comic, widget.page);
    _wait?.cancel();
    // Not for a series that is only passed on the way to another.
    _wait = Timer(const Duration(milliseconds: 150), () => _get(comic, widget.page));
  }

  Future<void> _get(String comic, int page) async {
    try {
      // Only LCS knows that a page got ready isn't being read.
      if (!ref.read(isCustomSourceProvider)) return;
      final raw = await ref.read(settingsProvider.future);
      if (!mounted) return;
      final whole = await ref.read(pageManifestProvider(comic).future);
      if (!mounted) return;
      final turned = ref.read(turnedPagesProvider)[comic];
      final sizes = whole == null ? null : turnSizes(whole, turned);
      final settings = withLayout(raw,
          own: ref.read(seriesLayoutProvider)[widget.seriesId],
          strip: isStripComic(sizes));
      final unit = layoutOf(settings) == 'double' && sizes != null
          ? pairPages(sizes, alone: ref.read(shiftedPairsProvider)[comic] ?? const {})
              .firstWhere((u) => u.contains(page), orElse: () => [page])
          : [page];
      final source = ref.read(activeSourceProvider);
      ImageProvider image(int p) {
        final url = ref.read(apiClientProvider).pageUrl(comic, p);
        return TurnedPageImage.of(
            CachedNetworkImageProvider(url, headers: {
              ...imageHeadersFor(source, url),
              // So that LCS doesn't start to copy the whole comic off its drive.
              'Sec-Purpose': 'prefetch',
            }),
            turned?[p] ?? 0);
      }

      final cleanup = pageCleanupOf(settings);
      for (final p in unit) {
        final mate = unit.where((q) => q != p).firstOrNull;
        await precacheImage(
          cleanup == null
              ? image(p)
              : CleanPageImage(image(p), cleanup,
                  mate: mate == null ? null : image(mate)),
          context,
          onError: (_, _) {},
        );
        if (!mounted) return;
      }
    } catch (_) {
      // The reader asks again, and says what is wrong.
    }
  }

  @override
  Widget build(BuildContext context) {
    _look();
    return widget.child;
  }
}
