import 'dart:io';

import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/providers/pro_provider.dart';
import 'package:comic_reader_app/services/local_import.dart' show sampleComicId;
import 'package:comic_reader_app/services/pro_offers.dart';
import 'package:comic_reader_app/services/review_prompt.dart';
import 'package:comic_reader_app/services/use_clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How someone who taps Next issue stops for the day.
enum _Stop { atTheEnd, midComic, neverCloses }

/// Someone new, for their first 40 comics, after the sample.
class _Reader {
  final String name, about;
  final int perDay, minutes;
  final bool next, downloads, private, zoom;

  final _Stop stop;

  /// Days from one reading day to the next.
  final int every;
  const _Reader(this.name, this.about,
      {this.perDay = 1,
      this.every = 1,
      this.minutes = 12,
      this.next = false,
      this.downloads = false,
      this.private = false,
      this.zoom = true,
      this.stop = _Stop.atTheEnd});
}

const _readers = [
  _Reader('Light', 'one comic every third day, closes each one', every: 3),
  _Reader('Steady', 'one comic a day, closes each one'),
  _Reader('Heavy', 'five comics a day, taps Next issue, closes the last one',
      perDay: 5, next: true),
  _Reader('Always Next', 'five a day, only ever closes part way through one',
      perDay: 5, next: true, stop: _Stop.midComic),
  _Reader('Never closes', 'five a day, taps Next issue, leaves by going Home',
      perDay: 5, next: true, stop: _Stop.neverCloses),
  _Reader('Server', 'two comics a day, downloads the first four',
      perDay: 2, downloads: true),
  _Reader('Flipper', 'six comics in the first hour, two minutes each',
      perDay: 6, minutes: 2),
  _Reader('No zoom', 'one comic a day, turned guided zoom off', zoom: false),
  _Reader('Private', 'one comic a day, all in private reading', private: true),
];

/// Runs the app's own rules in the order the reader calls them (look D):
/// opening, the end page, leaving. `reader_screen.dart` holds that order.
Future<List<(int, int, String)>> _live(_Reader who) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  var now = DateTime(2027, 2, 1, 19);
  offerClock = useClock = () => now;
  final clock = UseClock(prefs)..start();
  final seen = <(int, int, String)>[];
  var zoom = false;
  void page(int n, int day, FinishOffer? offer, ProFeature? again) {
    if (again != null) {
      seen.add((n, day, 'Pro page: free guided zoom is over (its line was passed)'));
    } else if (offer != null) {
      seen.add((
        n,
        day,
        offer == FinishOffer.page
            ? 'Pro page: general offer'
            : 'Pro note: general offer, another feature'
      ));
    }
  }

  int today() => now.difference(DateTime(2027, 2, 1)).inDays + 1;
  for (var n = 0; n <= 40; n++) {
    if (n > 1 && (n - 1) % who.perDay == 0) {
      if (who.stop == _Stop.midComic) {
        final again = takePassedTrial(prefs, pro: false);
        page(n, today(),
            again == null ? takePassedFinish(prefs, pro: false) : null, again);
      }
      now = now.add(Duration(days: who.every));
    }
    final id = n == 0 ? sampleComicId : 'c$n';
    final day = today();
    void see(String what) => seen.add((n, day, what));

    if (who.downloads && n > 0) {
      switch (useFreeDownloads(prefs, [id])) {
        case FreeDownload.over when n == freeDownloads + 1:
          offerSeen(prefs);
          see('Pro page (asked for): no free downloads left');
        case FreeDownload.over:
          break;
        case FreeDownload.last when mayOffer(prefs):
          offerSeen(prefs);
          see('Pro page: last free download');
        case FreeDownload.last || FreeDownload.allowed:
          see('note: ${freeDownloadsLeft(prefs)} free downloads left');
      }
    }

    // Opening.
    if (!zoom && claimZoomTrial(prefs, id)) zoom = true;
    if (!who.zoom && n > 0) zoom = false;
    if (zoom) {
      final was = inZoomTrial(prefs, id) && n > 1;
      if (!zoomTrialCovers(prefs, id)) {
        zoom = false;
        see(takeZoomTrialOffer(prefs)
            ? 'Pro page: free guided zoom is over'
            : 'note: free guided zoom is over');
      } else if (!was) {
        see('note: guided zoom is free here');
      }
    }
    now = now.add(Duration(minutes: who.minutes));
    if (who.private) continue;

    // The end page.
    await ReviewPrompt.recordFinish(id);
    final end = trialExitOffer(prefs, id, zoomOn: zoom, curlOn: false);
    final goesOn = who.next &&
        (n % who.perDay != 0 || who.stop != _Stop.atTheEnd);
    if (end != null) {
      see('Pro line on the end page: last free guided zoom comic');
      if (goesOn) passTrialOffer(prefs, ProFeature.zoom);
      continue;
    }
    if (passedFinishLine(prefs, server: false, zoomOffered: true, take: true) !=
        null) {
      see('Pro line on the end page: general offer');
      continue;
    }
    if (await ReviewPrompt.maybeAsk(request: () async {}, version: '1.4')) {
      see('RATING ask');
      continue;
    }
    // Leaving, or going on.
    if (goesOn) {
      passFinishOffer(prefs);
      continue;
    }
    final again = takePassedTrial(prefs, pro: false);
    page(n, day, again == null ? takeFinishOffer(prefs, pro: false) : null,
        again);
  }
  clock.stop();
  return seen;
}

bool _isPro(String what) => what.startsWith('Pro');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isStore = true);
  tearDown(() {
    isStore = false;
    offerClock = useClock = DateTime.now;
  });

  test('what a new reader sees, comic by comic (docs/pro-timeline.md)', () async {
    final page = StringBuffer('''
# What a new reader is shown in the first 40 comics

Made by `test/pro_timeline_test.dart` from the app's own rules, so it can't go
out of date. After a change: `UPDATE_TIMELINE=1 flutter test test/pro_timeline_test.dart`.

Comic 0 is the sample. Nothing here counts what someone opens by themselves.

Next issue never opens the Pro page, so nothing comes between two issues. What
it passed waits until the reader is closed, or, for who never closes it, for a
line on the end page.

Worst pile up: the steady reader. The sample counts as a finished comic, so the
general offer comes at comic 2, and the three days of rest then keep the end
page of the last free guided zoom comic from offering Pro.
''');
    for (final who in _readers) {
      final seen = await _live(who);
      page.write('\n## ${who.name}: ${who.about}\n\n');
      page.write('| Comic | Day | Shown |\n|---|---|---|\n');
      for (final (n, day, what) in seen) {
        page.write('| ${n == 0 ? 'sample' : n} | $day | $what |\n');
      }
      final pro = [for (final s in seen) if (_isPro(s.$3)) s];
      page.write('\nPro offers: ${pro.length}.'
          '${pro.isEmpty ? '' : ' Last one at comic ${pro.last.$1}.'}\n');

      // The rules, for every kind of reader.
      if (!who.private) {
        expect(pro.where((s) => s.$3.contains(': general offer')), isNotEmpty,
            reason: '${who.name} never gets the general offer');
      }
      for (final n in {for (final s in seen) s.$1}) {
        final asks = seen.where((s) =>
            s.$1 == n && (_isPro(s.$3) || s.$3.startsWith('RATING')));
        expect(asks.length, lessThan(2), reason: '${who.name}, comic $n');
      }
      final byItself = pro.where((s) => !s.$3.contains('asked for')).toList();
      for (var i = 1; i < byItself.length; i++) {
        expect(byItself[i].$2 - byItself[i - 1].$2,
            greaterThanOrEqualTo(offerRest.inDays),
            reason: who.name);
      }
    }
    final file = File('docs/pro-timeline.md');
    if (Platform.environment['UPDATE_TIMELINE'] == '1') {
      file.writeAsStringSync(page.toString());
    }
    expect(file.readAsStringSync(), page.toString());
  });
}
