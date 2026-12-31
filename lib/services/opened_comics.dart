import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show navigatorKey;
import '../config/layout_breakpoint.dart';
import '../models/server_source.dart';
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

  /// The server someone was on before the first comic opened from outside. It
  /// stays while they open more, until they were offered the way back.
  ServerSource? _server;
  int _turn = 0;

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
        await _import(navigator);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _import(NavigatorState navigator) async {
    final turn = ++_turn;
    final messenger = ScaffoldMessenger.of(navigator.context)
      ..removeCurrentSnackBar();
    final now = container.read(activeSourceProvider);
    if (now.type != SourceType.local) {
      _server = now.baseUrl.isEmpty ? null : now;
    }
    final server = _server;
    final back = server == null
        ? null
        : SnackBarAction(
            label: 'Back to server',
            onPressed: () => container
                .read(activeSourceIdProvider.notifier)
                .select(server.id));
    await importOpened(container, navigator, back: back, onClosed: () {
      // Another comic was opened over this one: the offer comes after that.
      if (back == null || turn != _turn || !messenger.mounted) return;
      if (container.read(activeSourceProvider).type != SourceType.local) return;
      messenger
          .showSnackBar(SnackBar(
              duration: const Duration(seconds: 8),
              // A bar with a button stays until it's tapped otherwise, over the
              // tabs.
              persist: false,
              actionOverflowThreshold: 1,
              content: Text(
                  'Showing comics on this ${LayoutBreakpoint.deviceNoun}.'),
              action: back))
          .closed
          .then((why) {
        if (why != SnackBarClosedReason.remove) _server = null;
      });
    });
  }
}
