import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart' show navigatorKey;
import '../../providers/app_breadcrumbs.dart';
import '../../providers/connectivity_provider.dart';
import '../../providers/lock_provider.dart';
import '../../providers/mirror_provider.dart';
import '../../providers/navigation_provider.dart';
import '../../providers/pro_provider.dart';
import '../../providers/providers.dart';
import '../../providers/read_tab_provider.dart';
import '../../providers/source_provider.dart';
import '../../providers/widget_sync.dart' show comicToContinue, widgetBridgeProvider;
import '../../screens/read_screen.dart';
import '../../screens/series_detail_screen.dart';
import '../../screens/stats_screen.dart';
import '../../widgets/pro_sheet.dart';

const widgetsArePro = 'Put your own comics in the widgets with Pro.';

/// Takes a tap on a widget to its place in the app (`widgetLink`), and "Continue
/// reading" from Siri or Shortcuts (`ContinueReading.swift`) to the comic.
///
/// A widget can be older than the app: the comic may be finished, locked or on
/// another server by now. Then the tap opens Read, and says nothing.
class WidgetLinks {
  WidgetLinks(this.container);
  final ProviderContainer container;

  String? _last;
  DateTime? _at;

  /// Call after the first frame: a tap can have opened the app.
  Future<void> start() =>
      container.read(widgetBridgeProvider).start((url) => open(url));

  Future<void> open(String url) async {
    // iOS 26 can hand over one tap twice.
    final now = clock.now();
    if (url == _last && now.difference(_at!).abs() < const Duration(seconds: 2)) {
      return;
    }
    _last = url;
    _at = now;
    final link = Uri.tryParse(url);
    if (link == null || link.scheme != 'spinrack') return;
    final source = container.read(activeSourceProvider);
    // Nothing set up yet: the first screen is the right one.
    if (source.baseUrl.isEmpty && link.host != 'pro') return;

    // Not one of the widgets, which are Pro: opening a comic is free.
    if (link.host == 'continue') return _continue();

    if (!container.read(proProvider)) {
      final context = _home(null);
      if (context != null) {
        await showProSheet(context, reason: widgetsArePro, feature: ProFeature.widgets);
      }
      return;
    }
    final id = link.queryParameters['id'] ?? '';
    final here = link.queryParameters['source'] == source.id;
    switch (link.host) {
      case 'read' when here && id.isNotEmpty:
        await _read(id);
      case 'series' when here && id.isNotEmpty:
        await _series(id);
      case 'library':
        _home(NavDestination.library);
      case 'stats'
          when container.read(connectivityProvider) ||
              !container.read(isCustomSourceProvider):
        final context = _home(NavDestination.read);
        if (context == null) return;
        await Navigator.of(context).push(MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/stats'),
            builder: (_) => const StatsScreen()));
      default:
        _home(NavDestination.read);
    }
  }

  /// Goes on with the comic read last. A locked or privately read one is passed
  /// over, also while the locks are open: it is asked for out loud, or by a
  /// button anyone can press. With nothing left, Read opens and says nothing.
  Future<void> _continue() async {
    // Already reading: that comic goes on, whichever it is.
    if (container.read(appBreadcrumbsProvider).comicId != null) return;
    final comic = await comicToContinue(container);
    if (comic == null) {
      _home(NavDestination.read);
      return;
    }
    await _read(comic.comicId);
  }

  Future<void> _read(String id) async {
    // Already reading it.
    if (container.read(appBreadcrumbsProvider).comicId == id) return;
    final db = container.read(mirrorDbProvider);
    final progress = (await db.watchReadingList().first)
        .where((p) => p.comicId == id)
        .firstOrNull;
    final hidden = await container.read(hiddenComicsProvider.future);
    final context = _home(NavDestination.read);
    if (context == null ||
        !context.mounted ||
        progress == null ||
        hidden.contains(id) ||
        container.read(hiddenSeriesProvider).ids.contains(progress.seriesId)) {
      return;
    }
    await Navigator.of(context).push(ReadScreen.readerAt(context, progress));
    container.invalidate(readTabProvider);
  }

  Future<void> _series(String id) async {
    final library = await container.read(mirrorDbProvider).watchLibrary().first;
    final series = library.where((m) => m.series.id == id).firstOrNull?.series;
    final context = _home(NavDestination.library);
    if (context == null ||
        !context.mounted ||
        series == null ||
        container.read(hiddenSeriesProvider).covers(series)) {
      return;
    }
    await Navigator.of(context).push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/series-detail'),
        builder: (_) => SeriesDetailScreen(seriesId: id)));
  }

  /// Closes what is open over the tabs and shows [tab]'s, or the one that was
  /// there. A context below the navigator, to open something from.
  BuildContext? _home(NavDestination? tab) {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return null;
    navigator.popUntil((r) => r.isFirst);
    if (tab != null) container.read(navigationProvider.notifier).go(tab);
    return navigator.overlay?.context;
  }
}
