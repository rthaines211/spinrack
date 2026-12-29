import '../models/reading_session.dart';

/// Look D's Stats: what was read on a day, or in a week of a month, as one
/// panel of a comic page.
class ReadingPanel {
  /// "Friday", "Today", "Dec 7 to 13", "This week".
  final String label;

  /// [label] for a small panel: "Fri".
  final String short;
  final int pages, seconds;

  /// The comic most of its pages came from.
  final ReadingSession most;

  const ReadingPanel(
      {required this.label,
      required this.short,
      required this.pages,
      required this.seconds,
      required this.most});
}

const _days = [
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', //
];
const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', //
  'September', 'October', 'November', 'December',
];

String monthName(DateTime d) => _months[d.month - 1];

/// [d]'s calendar day where the reader is.
DateTime _date(DateTime d) {
  final l = d.toLocal();
  return DateTime(l.year, l.month, l.day);
}

/// Whole calendar days, so a clock change neither skips nor repeats one.
DateTime _add(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

/// The oldest day either page shows: six days ago or the 1st, whichever is
/// earlier.
DateTime panelsSince(DateTime now) {
  final week = _add(_date(now), -6), month = DateTime(now.year, now.month);
  return week.isBefore(month) ? week : month;
}

ReadingPanel? _panel(Iterable<ReadingSession> sessions,
    {required String label, required String short}) {
  final pages = <String, int>{};
  var total = 0, seconds = 0;
  ReadingSession? most;
  for (final s in sessions) {
    total += s.pagesRead;
    seconds += s.durationS;
    final n = pages[s.comicId] = (pages[s.comicId] ?? 0) + s.pagesRead;
    if (most == null || n > pages[most.comicId]!) most = s;
  }
  return total == 0 || most == null
      ? null
      : ReadingPanel(
          label: label, short: short, pages: total, seconds: seconds, most: most);
}

/// The last seven days, oldest first. A day with nothing read has no panel.
List<ReadingPanel> weekPanels(List<ReadingSession> sessions, DateTime now) {
  final today = _date(now);
  return [
    for (var i = 6; i >= 0; i--)
      ?() {
        final day = _add(today, -i), name = _days[day.weekday - 1];
        return _panel(sessions.where((s) => _date(s.startedAt) == day),
            label: i == 0 ? 'Today' : name,
            short: i == 0 ? 'Today' : name.substring(0, 3));
      }(),
  ];
}

/// This month so far, a panel for each week (Monday to Sunday).
List<ReadingPanel> monthPanels(List<ReadingSession> sessions, DateTime now) {
  final today = _date(now), panels = <ReadingPanel>[];
  final month = _months[now.month - 1].substring(0, 3);
  var from = DateTime(now.year, now.month);
  while (!from.isAfter(today)) {
    var to = _add(from, 7 - from.weekday);
    final current = !to.isBefore(today);
    if (to.month != from.month) to = DateTime(now.year, now.month + 1, 0);
    final label = current
        ? 'This week'
        : from == to
            ? '$month ${from.day}'
            : '$month ${from.day} to ${to.day}';
    final panel = _panel(
        sessions.where((s) {
          final d = _date(s.startedAt);
          return !d.isBefore(from) && !d.isAfter(to);
        }),
        label: label,
        short: label);
    if (panel != null) panels.add(panel);
    from = _add(to, 1);
  }
  return panels;
}

/// How many panels go in each row of a page of [n], tall or [wide].
List<int> panelRows(int n, {bool wide = false}) => (wide
        ? const [
            <int>[], [1], [2], [1, 2], [2, 2], [2, 3], [2, 2, 2], [2, 3, 2], //
          ]
        : const [
            <int>[], [1], [1, 1], [2, 1], [1, 2, 1], [2, 1, 2], [2, 1, 2, 1], //
            [2, 1, 2, 2],
          ])[n.clamp(0, 7)];

/// How a row's width is shared: by pages, but no panel gets too thin for its
/// caption and number.
List<double> panelShares(List<int> pages) {
  if (pages.length == 1) return const [1];
  final least = pages.length == 2 ? .38 : .28;
  final total = pages.fold(0, (a, b) => a + b);
  final spare = 1 - least * pages.length;
  return [for (final p in pages) least + spare * (total == 0 ? 0 : p / total)];
}

/// One day of the reading history.
typedef HistoryDay = ({String label, List<ReadingSession> sessions});

/// [sessions] (newest first) by day: "Today", "Yesterday", "Friday", then the
/// date.
List<HistoryDay> historyDays(List<ReadingSession> sessions, DateTime now) {
  final today = _date(now), days = <HistoryDay>[];
  DateTime? last;
  for (final s in sessions) {
    final day = _date(s.startedAt);
    if (day != last) {
      last = day;
      final ago = DateTime.utc(today.year, today.month, today.day)
          .difference(DateTime.utc(day.year, day.month, day.day))
          .inDays;
      days.add((
        label: switch (ago) {
          <= 0 => 'Today',
          1 => 'Yesterday',
          < 7 => _days[day.weekday - 1],
          _ => '${_months[day.month - 1]} ${day.day}'
              '${day.year == today.year ? '' : ', ${day.year}'}',
        },
        sessions: [],
      ));
    }
    days.last.sessions.add(s);
  }
  return days;
}

/// "2h 5m", "45 min".
String formatReadFor(int seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 60) return '${minutes < 1 && seconds > 0 ? 1 : minutes} min';
  return minutes % 60 == 0
      ? '${minutes ~/ 60}h'
      : '${minutes ~/ 60}h ${minutes % 60}m';
}
