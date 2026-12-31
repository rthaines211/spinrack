import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/services/review_prompt.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A year of each kind of reader, from the day they install SpinRack, with a
/// new version every five weeks. The table in docs/app-store/rating-asks.md
/// comes from here: change both together.
void main() {
  setUp(() {
    isStore = true;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => isStore = false);

  final start = DateTime(2027, 2, 1, 21); // a Monday

  /// The days on which someone was asked. [finishes] is how many comics they
  /// finish on a day; [reads], a long book they never finish.
  Future<List<int>> year({
    int Function(int day)? finishes,
    bool Function(int day)? reads,
    int? buysOn,
    int? declinesOn,
    bool Function(int day)? serverLost,
    bool looksAtStats = false,
  }) async {
    final asks = <int>[];
    var inARow = 0, issue = 0;
    for (var d = 0; d < 365; d++) {
      final now = DateTime(start.year, start.month, start.day + d, 21);
      Future<void> ask(AskMoment moment) async {
        if (await ReviewPrompt.maybeAsk(
            moment: moment,
            request: () async {},
            version: '1.${4 + d ~/ 35}.0',
            now: now)) {
          asks.add(d);
        }
      }

      if (serverLost?.call(d) ?? false) await ReviewPrompt.serverLost(now: now);
      if (d == declinesOn) await ReviewPrompt.proDeclined(now: now);
      if (d == buysOn) await ReviewPrompt.proBought();
      final n = finishes?.call(d) ?? 0;
      for (var i = 0; i < n; i++) {
        await ReviewPrompt.recordFinish('s/${issue++}');
        await ask(AskMoment.finish);
      }
      final read = reads?.call(d) ?? false;
      if (read) {
        await ReviewPrompt.recordReadingDay(now: now);
        await ask(AskMoment.longBook);
      }
      inARow = n > 0 || read ? inARow + 1 : 0;
      if (looksAtStats && inARow >= 7) await ask(AskMoment.fullWeek);
    }
    return asks;
  }

  int steady(int d) => const {0, 2, 5}.contains(d % 7) ? 1 : 0;

  final readers = <String, (Future<List<int>> Function(), List<int>)>{
    'reads one comic and leaves': (
      () => year(finishes: (d) => d == 0 ? 1 : 0),
      []
    ),
    'light, one comic every two weeks': (
      () => year(finishes: (d) => d % 14 == 0 ? 1 : 0),
      [14, 140, 266]
    ),
    'steady, three comics a week': (
      () => year(finishes: steady),
      [2, 124, 245]
    ),
    'heavy, two comics a day': (
      () => year(finishes: (_) => 2),
      [0, 120, 240]
    ),
    'long books only, every day': (
      () => year(reads: (_) => true),
      [4]
    ),
    'steady, says Not now, buys later': (
      () => year(finishes: steady, declinesOn: 5, buysOn: 50),
      [2, 54, 175]
    ),
    'steady, buys Pro after four months': (
      () => year(finishes: steady, buysOn: 120),
      [2, 124, 245]
    ),
    'steady, buys Pro on day 180': (
      () => year(finishes: steady, buysOn: 180),
      [2, 124, 182]
    ),
    'heavy, buys Pro, looks at Stats': (
      () => year(finishes: (_) => 2, buysOn: 3, looksAtStats: true),
      [0, 35, 155]
    ),
    'long books, Pro, looks at Stats': (
      () => year(reads: (_) => true, buysOn: 3, looksAtStats: true),
      [4, 124]
    ),
    'steady, away from the server on weekdays': (
      () => year(finishes: steady, serverLost: (d) => d % 7 < 5),
      [2, 124, 245]
    ),
  };
  for (final MapEntry(key: name, value: (run, expected)) in readers.entries) {
    test(name, () async {
      final asks = await run();
      expect(asks.length, lessThanOrEqualTo(ReviewPrompt.yearlyAsks));
      expect(asks, expected);
    });
  }
}
