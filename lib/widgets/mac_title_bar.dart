import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../providers/mac_first_run_provider.dart';
import '../providers/reader_menu_provider.dart';
import 'desktop_sidebar.dart';

/// Colours the window's title bar to continue the page under it: ink over the
/// sidebar and paper over the rest, or one colour where there's no sidebar.
/// `MainFlutterWindow.swift` paints it; the content still starts below the bar,
/// so nothing sits under the window buttons.
class MacTitleBar extends ConsumerStatefulWidget {
  final Widget child;
  const MacTitleBar({super.key, required this.child});

  /// The name of the page in front; null for the shell. Menus and dialogs
  /// don't count.
  static final page = ValueNotifier<String?>(null);

  /// What the question or panel in front lays over the page, for the bar too:
  /// see-through when there's none.
  static final dim = ValueNotifier(const Color(0x00000000));

  /// One for the app's life: `ComicReaderApp` rebuilds its observer list, and
  /// a new one wouldn't know the pages already open.
  static final observer = MacPageObserver();

  static const channel = MethodChannel('app.spinrack/window');

  @override
  ConsumerState<MacTitleBar> createState() => _MacTitleBarState();
}

class _MacTitleBarState extends ConsumerState<MacTitleBar> {
  Map<String, Object>? _sent;
  String _title = '';
  late final ReaderWindowNotifier _reader = ref.read(readerWindowProvider);

  @override
  void initState() {
    super.initState();
    MacTitleBar.page.addListener(_changed);
    _reader.addListener(_changed);
    MacTitleBar.dim.addListener(_changed);
    macInkWidth.addListener(_changed);
  }

  @override
  void dispose() {
    MacTitleBar.page.removeListener(_changed);
    _reader.removeListener(_changed);
    MacTitleBar.dim.removeListener(_changed);
    macInkWidth.removeListener(_changed);
    super.dispose();
  }

  void _changed() => setState(() {});

  Future<void> _send(String method, Object what) async {
    try {
      await MacTitleBar.channel.invokeMethod(method, what);
    } on MissingPluginException {
      // Under test, or an older window: the standard title bar stays.
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = MacTitleBar.page.value;
    final sidebar = page == null && ref.watch(macFirstRunProvider) == false;
    final c = ShopColors.watch(ref, context);
    // The strip above a comic goes on in the color around its pages.
    final comic = _reader.value;
    final rest = page == '/reader'
        ? comic?.background ?? Colors.black
        : context.scheme.bg;
    final dim = MacTitleBar.dim.value;
    final bar = <String, Object>{
      // Along with the sidebar while it slides.
      'split':
          sidebar ? macInkWidth.value ?? macSidebarWidth(context, ref) : 0.0,
      'left': Color.alphaBlend(dim, c.side).toARGB32(),
      'right': Color.alphaBlend(dim, rest).toARGB32(),
      'dark': page == '/reader'
          ? ThemeData.estimateBrightnessForColor(rest) == Brightness.dark
          : context.scheme.dark,
    };
    if (_sent == null || bar.entries.any((e) => _sent![e.key] != e.value)) {
      _sent = bar;
      unawaited(_send('titleBar', bar));
    }
    // What the Window menu and Mission Control call this window; '' is LCS's
    // own name.
    final title = comic?.title ?? '';
    if (title != _title) {
      _title = title;
      unawaited(_send('title', title));
    }
    return widget.child;
  }
}

/// Keeps [MacTitleBar.page] and [MacTitleBar.dim].
class MacPageObserver extends NavigatorObserver {
  /// The pages, and the boxes that dim what's under them, in order.
  final _routes = <ModalRoute<dynamic>>[];

  static bool _dims(Route<dynamic>? route) =>
      route is ModalRoute && route is! PageRoute && route.barrierColor != null;

  void _update() {
    // After the frame: these callbacks can run mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final top = _routes.whereType<PageRoute<dynamic>>().lastOrNull;
      MacTitleBar.page.value = top == null || top.isFirst
          ? null
          : top.settings.name ?? 'page';
      _dim();
    });
  }

  /// As dark as the barriers over the page in front are now.
  void _dim() {
    var over = const Color(0x00000000);
    for (final r in _routes) {
      if (r is PageRoute) {
        over = const Color(0x00000000);
        continue;
      }
      final color = r.barrierColor!;
      // As ModalRoute fades its own barrier.
      final t = r.barrierCurve.transform(r.animation?.value ?? 1);
      over = Color.alphaBlend(
          Color.lerp(color.withValues(alpha: 0), color, t)!, over);
    }
    MacTitleBar.dim.value = over;
  }

  void _add(Route<dynamic> route, [int? at]) {
    if (route is! PageRoute && !_dims(route)) return;
    _routes.insert(at ?? _routes.length, route as ModalRoute<dynamic>);
    if (_dims(route)) {
      route.animation?.addListener(_dim);
      route.animation?.addStatusListener((status) {
        if (status.isDismissed && !route.isActive) _drop(route);
      });
    }
    _update();
  }

  void _drop(Route<dynamic>? route) {
    if (!_routes.remove(route)) return;
    if (_dims(route)) {
      (route! as ModalRoute<dynamic>).animation?.removeListener(_dim);
    }
    _update();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) _routes.clear(); // a new navigator
    _add(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // A box goes when its barrier has faded.
    if (_dims(route) &&
        !((route as ModalRoute<dynamic>).animation?.isDismissed ?? true)) {
      return;
    }
    _drop(route);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _drop(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = _routes.indexWhere((r) => r == oldRoute);
    if (at < 0) return;
    _drop(oldRoute);
    if (newRoute != null) _add(newRoute, at);
  }
}
