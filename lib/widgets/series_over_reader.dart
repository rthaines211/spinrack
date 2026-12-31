import 'package:flutter/material.dart';

import '../screens/series_detail_screen.dart' show SeriesDetailScreen;
import 'desktop_series_detail.dart';
import 'look_motion.dart' show lookStill;

/// Mac: marks LCS's series page where it is over the comic it was opened from.
/// What it opens then takes that comic's place.
class SeriesOverReader extends InheritedWidget {
  final String comicId;
  const SeriesOverReader(
      {super.key, required this.comicId, required super.child});

  static SeriesOverReader? of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SeriesOverReader>();

  @override
  bool updateShouldNotify(SeriesOverReader old) => old.comicId != comicId;
}

/// The page itself; it answers [SeriesDetailScreen.replacedResult] when another
/// comic was opened from it. [from] names the comic Back goes to.
Route<String> seriesOverReaderRoute(
        {required String seriesId,
        required String comicId,
        required String from}) =>
    PageRouteBuilder<String>(
      settings: const RouteSettings(name: '/series-detail'),
      transitionDuration: const Duration(milliseconds: 150),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (context, _, _) => SeriesOverReader(
        comicId: comicId,
        child: Scaffold(
          body: DesktopSeriesDetail(
            seriesId: seriesId,
            backTo: from,
            onBack: () => Navigator.of(context).pop(),
          ),
        ),
      ),
      transitionsBuilder: (context, open, _, child) => lookStill(context)
          ? child
          : FadeTransition(opacity: open, child: child),
    );
