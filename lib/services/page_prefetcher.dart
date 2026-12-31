import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

class PagePrefetcher {
  static const int _defaultPrefetchCount = 5;
  static const int _boostPrefetchCount = 8;
  static const int _rapidReadThreshold = 3;
  static const Duration _speedWindow = Duration(milliseconds: 2000);
  static const Duration _cooldownDuration = Duration(seconds: 4);

  final int totalPages;
  final String Function(int page) pageUrlBuilder;
  /// The image the reader will show for a page, given the page as it comes
  /// from the server (page cleanup); null = the page itself. Must match the
  /// reader's, or a page is prepared twice.
  ImageProvider Function(int page, ImageProvider image)? shownAs;

  /// Auth headers for a page URL (`imageHeadersFor` the active source).
  final Map<String, String> Function(String url) headersFor;

  /// How many pages before the one being read are kept ready too, for turning
  /// back. LCS on the Mac sets it; elsewhere pages behind aren't loaded.
  int behind = 0;

  int _prefetchCount = _defaultPrefetchCount;
  final List<DateTime> _recentPageTimes = [];
  Timer? _cooldownTimer;
  final Map<int, ({ImageStream stream, ImageStreamListener listener})> _inflightHandles = {};

  PagePrefetcher({
    required this.totalPages,
    required this.pageUrlBuilder,
    this.headersFor = _noHeaders,
  });

  /// The next pages in reading order, with those [behind] right after the
  /// nearest one. Indices run 0 → n in RTL too (only the
  /// PageView is reversed), so RTL needs no special case.
  List<int> prefetchRange({required int currentPage}) {
    final List<int> pages = [];
    for (int i = 1; i <= _prefetchCount; i++) {
      final target = currentPage + i;
      if (target >= 0 && target < totalPages) {
        pages.add(target);
      }
      if (i == 1) {
        for (int b = 1; b <= behind && currentPage - b >= 0; b++) {
          pages.add(currentPage - b);
        }
      }
    }
    return pages;
  }

  void onPageChanged({
    required int currentPage,
    required BuildContext context,
  }) {
    _updateSpeed();
    _clearInflightTracking();

    final pages = prefetchRange(currentPage: currentPage);
    _precachePages(pages, context);
  }

  /// Same URL and headers the page widget uses, so both share one cache entry.
  CachedNetworkImageProvider pageImage(int page) {
    final url = pageUrlBuilder(page);
    return CachedNetworkImageProvider(url, headers: headersFor(url));
  }

  /// [pageImage] as the reader shows it.
  ImageProvider providerFor(int page) {
    final image = pageImage(page);
    return shownAs?.call(page, image) ?? image;
  }

  static Map<String, String> _noHeaders(String _) => const {};

  void _precachePages(List<int> pages, BuildContext context) {
    for (final page in pages) {
      if (_inflightHandles.containsKey(page)) continue;
      final provider = providerFor(page);
      final stream = provider.resolve(const ImageConfiguration());
      final listener = ImageStreamListener(
        (info, sync) => _inflightHandles.remove(page),
        onError: (err, stack) => _inflightHandles.remove(page),
      );
      stream.addListener(listener);
      _inflightHandles[page] = (stream: stream, listener: listener);
    }
  }

  void _updateSpeed() {
    final now = DateTime.now();
    _recentPageTimes.removeWhere(
      (t) => now.difference(t).inMilliseconds > _speedWindow.inMilliseconds,
    );
    _recentPageTimes.add(now);

    if (_recentPageTimes.length >= _rapidReadThreshold) {
      _prefetchCount = _boostPrefetchCount;
    }

    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(_cooldownDuration, () {
      _prefetchCount = _defaultPrefetchCount;
    });
  }

  void _clearInflightTracking() {
    for (final entry in _inflightHandles.values) {
      entry.stream.removeListener(entry.listener);
    }
    _inflightHandles.clear();
  }

  void onPageJump({
    required int targetPage,
    required BuildContext context,
  }) {
    _recentPageTimes.clear();
    _prefetchCount = _defaultPrefetchCount;
    _clearInflightTracking();

    final pages = prefetchRange(currentPage: targetPage);
    _precachePages(pages, context);
  }

  @visibleForTesting
  void onPageChangedForTest() {
    _updateSpeed();
  }

  @visibleForTesting
  void onPageJumpForTest() {
    _recentPageTimes.clear();
    _prefetchCount = _defaultPrefetchCount;
    _clearInflightTracking();
  }

  void dispose() {
    _cooldownTimer?.cancel();
    _clearInflightTracking();
    _recentPageTimes.clear();
  }
}
