import '../models/reading_session.dart';
import '../models/series.dart';
import '../models/stats_summary.dart' show SeriesPages;

/// One calendar year of reading, where the reader is.
class ComicYear {
  final int year;
  final int pages, seconds;

  /// Comics read to the end this year. Marking one as read isn't reading it.
  final int finished;

  /// Most days in a row with a page read, inside the year.
  final int streak;

  /// Pages by month, January first.
  final List<int> months;

  /// The series read most, at most five.
  final List<SeriesPages> topSeries;

  const ComicYear(
      {required this.year,
      required this.pages,
      required this.seconds,
      required this.finished,
      required this.streak,
      required this.months,
      required this.topSeries});

  /// The month with the most pages, 1 to 12.
  int get bestMonth {
    var best = 0;
    for (var i = 1; i < 12; i++) {
      if (months[i] > months[best]) best = i;
    }
    return best + 1;
  }
}

/// [year] from [sessions], or null when nothing was read in it.
///
/// [finished] is when each finished comic was last read, by comic id. A
/// finished comic counts in the year it was finished, and only with a session
/// in that year: one that was only marked as read has none.
///
/// Series are named from [library]; one that isn't there any more counts in
/// the numbers and isn't named. What must stay out (locked series, private
/// reading) is left out of [sessions] before this.
ComicYear? comicYear(int year, Iterable<ReadingSession> sessions,
    {required Map<String, DateTime> finished,
    required Map<String, Series> library}) {
  final months = List.filled(12, 0);
  final days = <DateTime>{};
  final comics = <String>{};
  final series = <String, (int pages, int seconds)>{};
  var pages = 0, seconds = 0;
  for (final s in sessions) {
    final at = s.startedAt.toLocal();
    if (at.year != year || s.pagesRead <= 0) continue;
    pages += s.pagesRead;
    seconds += s.durationS;
    months[at.month - 1] += s.pagesRead;
    // UTC days are all 24 hours, so a clock change doesn't break a streak.
    days.add(DateTime.utc(at.year, at.month, at.day));
    comics.add(s.comicId);
    final (p, t) = series[s.seriesId] ?? (0, 0);
    series[s.seriesId] = (p + s.pagesRead, t + s.durationS);
  }
  if (pages == 0) return null;

  var streak = 0, run = 0;
  DateTime? last;
  for (final day in days.toList()..sort()) {
    run = last != null && day.difference(last).inDays == 1 ? run + 1 : 1;
    if (run > streak) streak = run;
    last = day;
  }

  final top = [
    for (final e in series.entries)
      if (library[e.key] case final s? when s.name.isNotEmpty)
        SeriesPages(
            seriesId: s.id,
            name: s.name,
            pages: e.value.$1,
            timeReadS: e.value.$2,
            coverUrl: s.coverUrl),
  ]..sort((a, b) => b.pages.compareTo(a.pages));

  return ComicYear(
    year: year,
    pages: pages,
    seconds: seconds,
    finished:
        comics.where((id) => finished[id]?.toLocal().year == year).length,
    streak: streak,
    months: months,
    topSeries: top.take(5).toList(),
  );
}

/// The year to open on: this one, but in January the one that just ended.
ComicYear yearToShow(List<ComicYear> years, DateTime now) =>
    (now.month == 1
        ? years.where((y) => y.year == now.year - 1).firstOrNull
        : null) ??
    years.first;
