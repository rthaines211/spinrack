import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Mac: the open comic as the menu bar needs it: what is dimmed and what has a
/// tick.
typedef ReaderMenu = ({
  /// 'single' | 'double' | 'scroll'.
  String layout,
  bool guided,
  bool canGuide,
  bool canGoOn,
  bool canGoBack,
  bool hasNextIssue,

  /// A page is on screen, not the end page.
  bool onPage,
  bool bookmarked,

  /// The next page is to the left.
  bool rtl,
});

/// Null while no comic is in front.
class ReaderMenuNotifier extends ValueNotifier<ReaderMenu?> {
  ReaderMenuNotifier() : super(null);

  Object? _reader;

  void show(Object reader, ReaderMenu? menu) {
    _reader = reader;
    value = menu;
  }

  /// [reader] closed. The next issue's may have taken over already.
  void leave(Object reader) {
    if (_reader != reader) return;
    _reader = null;
    value = null;
  }
}

// Never disposed: a closing reader leaves it after the app itself may be gone.
final readerMenuProvider = Provider((ref) => ReaderMenuNotifier());

/// Mac: the open comic's name for the window, and the color around its pages
/// for the window's title bar. Kept while something is over the comic.
class ReaderWindowNotifier
    extends ValueNotifier<({String title, Color background})?> {
  ReaderWindowNotifier() : super(null);

  Object? _reader;

  void show(Object reader, ({String title, Color background}) window) {
    _reader = reader;
    value = window;
  }

  /// [reader] closed. The next issue's may have taken over already.
  void leave(Object reader) {
    if (_reader != reader) return;
    _reader = null;
    value = null;
  }
}

// Never disposed, as [readerMenuProvider].
final readerWindowProvider = Provider((ref) => ReaderWindowNotifier());
