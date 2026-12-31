import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show navigatorKey;
import '../providers/local_import_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/source_provider.dart';
import 'comic_files.dart' show comicFileExtensions;
import '../widgets/local_import_button.dart';

/// Comics opened with SpinRack from Files, Mail or a share sheet, or dropped on
/// the Library (iOS only; `OpenedComics` in OpenedComics.swift holds them until
/// they're asked for).
/// They are imported like picked ones, and a single one opens.
class OpenedComics {
  OpenedComics(this.container);
  final ProviderContainer container;

  static const _channel = MethodChannel('app.comic_reader/opened');
  bool _busy = false;
  bool _more = false;

  /// Call after the first frame: a comic can have opened the app.
  Future<void> start() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'canDrop') return canDrop;
      if (call.method == 'opened') open().ignore();
    });
    final waiting = await _channel
        .invokeMethod<bool>('start', {'extensions': comicFileExtensions});
    if (waiting ?? false) await open();
  }

  /// Whether comics dragged over the app may be dropped now: on the Library,
  /// with nothing open over it and no import running.
  bool get canDrop {
    final navigator = navigatorKey.currentState;
    return navigator != null &&
        !navigator.canPop() &&
        container.read(navigationProvider) == NavDestination.library &&
        container.read(activeSourceProvider).baseUrl.isNotEmpty &&
        !container.read(localImportProvider.notifier).busy;
  }

  Future<void> open() async {
    _more = true;
    if (_busy) return; // the one that runs takes these after its own
    _busy = true;
    try {
      while (_more) {
        // An import, or its picker, is still going: these wait their turn.
        // ponytail: looks twice a second; only while something is in the way.
        while (container.read(localImportProvider.notifier).busy) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
        _more = false;
        final navigator = navigatorKey.currentState;
        if (navigator == null) return;
        navigator.popUntil((r) => r.isFirst);
        await importOpened(container, navigator);
      }
    } finally {
      _busy = false;
    }
  }
}
