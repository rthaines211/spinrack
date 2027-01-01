import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/comic_info.dart';
import 'reading_order.dart';

/// The comic that is open on the Mac, for Handoff: macOS shows it in the Dock of
/// someone's own iPad, when SpinRack there knows [HandoffPage] (`Handoff.swift`).
/// Nothing goes to a server, and nothing without iCloud's own Handoff.
class HandoffPage {
  const HandoffPage({
    required this.server,
    required this.comic,
    required this.page,
    required this.pages,
    required this.title,
  });

  /// Null where there is nothing to hand over: the comic isn't open yet, or the LCS is
  /// too old to say who it is, so that an iPad couldn't tell it from another.
  static HandoffPage? of(
      {required String? server,
      required String comic,
      required ComicInfo? info,
      required int page}) {
    if (info == null || info.pageCount <= 0 || server == null || server.isEmpty) return null;
    final series = info.series ?? '';
    return HandoffPage(
      server: server,
      comic: comic,
      page: page.clamp(0, info.pageCount - 1),
      pages: info.pageCount,
      title: series.isEmpty ? info.title : issueTitle(series, info.number),
    );
  }

  final String server, comic, title;

  /// From 0, as LCS counts them.
  final int page, pages;

  Map<String, Object> toMap() => {
        'v': 1,
        'server': server,
        'comic': comic,
        'page': page,
        'pages': pages,
        'title': title,
      };

  @override
  bool operator ==(Object other) => other is HandoffPage && mapEquals(toMap(), other.toMap());

  @override
  int get hashCode => Object.hash(server, comic, page, pages, title);
}

/// What is on offer now. Two readers can be up for a moment, when one comic follows
/// another: only the newest one that showed something takes it away again.
class Handoff {
  Handoff._();
  static const channel = MethodChannel('app.spinrack/handoff');
  static Object? _owner;
  static HandoffPage? _shown;

  static void show(Object owner, HandoffPage? page) {
    if (page == null || (identical(owner, _owner) && page == _shown)) return;
    _owner = owner;
    _shown = page;
    _send('show', page.toMap());
  }

  static void leave(Object owner) {
    if (!identical(owner, _owner)) return;
    _owner = _shown = null;
    _send('clear');
  }

  static void _send(String method, [Object? arguments]) =>
      channel.invokeMethod<void>(method, arguments).catchError(
          (Object e) => debugPrint('Handoff: $e'),
          test: (e) => e is PlatformException || e is MissingPluginException);
}
