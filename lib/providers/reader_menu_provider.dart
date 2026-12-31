import 'package:flutter/foundation.dart';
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
