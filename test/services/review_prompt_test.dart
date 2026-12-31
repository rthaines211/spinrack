import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/services/review_prompt.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late int asked;
  var n = 0;
  Future<void> finish() => ReviewPrompt.recordFinish('s/${n++}');
  Future<void> request() async => asked++;
  final day0 = DateTime(2027, 1, 20, 21);
  DateTime day(int n) => day0.add(Duration(days: n));
  // Each version comes 130 days after the one before, unless [at] says when.
  Future<bool> askOn(String version, {int? at, AskMoment moment = AskMoment.finish}) =>
      ReviewPrompt.maybeAsk(
          request: request,
          version: version,
          moment: moment,
          now: day(at ?? 130 * int.parse(version.replaceAll('.', ''))));

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    asked = 0;
    isStore = true;
  });
  tearDown(() => isStore = false);

  test('asks once, only after the 2nd finished issue', () async {
    expect(ReviewPrompt.firstAsk, 2);
    for (var i = 0; i < ReviewPrompt.firstAsk - 1; i++) {
      await finish();
    }
    await ReviewPrompt.maybeAsk(request: request, version: '1.0.8');
    expect(asked, 0);

    await finish();
    await ReviewPrompt.maybeAsk(request: request, version: '1.0.8');
    expect(asked, 1);

    await finish();
    await ReviewPrompt.maybeAsk(request: request, version: '1.0.8');
    expect(asked, 1);
  });

  test('never asks in the personal build', () async {
    isStore = false;
    for (var i = 0; i < ReviewPrompt.firstAsk; i++) {
      await finish();
    }
    await ReviewPrompt.maybeAsk(request: request, version: '1.0.8');
    expect(asked, 0);
  });

  test('maybeAsk says whether it asked', () async {
    for (var i = 0; i < ReviewPrompt.firstAsk; i++) {
      await finish();
    }
    expect(await ReviewPrompt.maybeAsk(request: request, version: '1.0.8'), isTrue);
    expect(await ReviewPrompt.maybeAsk(request: request, version: '1.0.8'), isFalse);
  });

  group('Pro offer after a finished issue', () {
    test('once, from the 3rd finish, without Pro', () async {
      final p = await SharedPreferences.getInstance();
      for (var i = 0; i < finishOfferAfter - 1; i++) {
        await finish();
      }
      expect(takeFinishOffer(p, pro: false), isFalse);
      await finish();
      expect(takeFinishOffer(p, pro: false), isTrue);
      expect(takeFinishOffer(p, pro: false), isFalse);
    });

    test('never with Pro or in the personal build', () async {
      final p = await SharedPreferences.getInstance();
      for (var i = 0; i < finishOfferAfter; i++) {
        await finish();
      }
      expect(takeFinishOffer(p, pro: true), isFalse);
      isStore = false;
      expect(takeFinishOffer(p, pro: false), isFalse);
    });
  });

  test('a re-read issue counts once', () async {
    final p = await SharedPreferences.getInstance();
    for (var i = 0; i < 5; i++) {
      await ReviewPrompt.recordFinish('s/same');
    }
    expect(ReviewPrompt.finishedCount(p), 1);
    await ReviewPrompt.recordFinish('other/same'); // same id, other source
    expect(ReviewPrompt.finishedCount(p), 2);
  });

  test('keeps a count from an older version', () async {
    SharedPreferences.setMockInitialValues({'review_finished_count': 1});
    final p = await SharedPreferences.getInstance();
    await ReviewPrompt.recordFinish('s/new');
    expect(ReviewPrompt.finishedCount(p), 2);
    expect(await ReviewPrompt.maybeAsk(request: request, version: '1.0.8'), isTrue);
  });

  group('per version', () {
    test('asks once per version, after 3 more finished issues', () async {
      for (var i = 0; i < ReviewPrompt.firstAsk; i++) {
        await finish();
      }
      expect(await askOn('1.0.8'), isTrue);
      for (var i = 0; i < 5; i++) {
        await finish();
      }
      expect(await askOn('1.0.8'), isFalse, reason: 'same version');
      expect(await askOn('1.0.9'), isTrue);
      expect(await askOn('1.1.0'), isFalse, reason: 'no new finishes since');
    });

    test('a new version waits for 3 more finishes', () async {
      for (var i = 0; i < ReviewPrompt.firstAsk; i++) {
        await finish();
      }
      expect(await askOn('1.0.8'), isTrue);
      for (var i = 0; i < ReviewPrompt.askAgain - 1; i++) {
        await finish();
        expect(await askOn('1.0.9'), isFalse);
      }
      await finish();
      expect(await askOn('1.0.9'), isTrue);
      expect(asked, 2);
    });

    test('an ask from 1.0.7 or earlier counts from the update', () async {
      SharedPreferences.setMockInitialValues(
          {'review_finished_count': 7, 'review_prompt_asked': true});
      expect(await askOn('1.0.8'), isFalse);
      for (var i = 0; i < ReviewPrompt.askAgain - 1; i++) {
        await finish();
        expect(await askOn('1.0.8'), isFalse);
      }
      await finish();
      expect(await askOn('1.0.8'), isTrue);
      expect(asked, 1);
    });

    test('works without a version from the platform', () async {
      for (var i = 0; i < ReviewPrompt.firstAsk; i++) {
        await finish();
      }
      expect(await ReviewPrompt.maybeAsk(request: request), isTrue);
      await finish();
      await finish();
      await finish();
      expect(await ReviewPrompt.maybeAsk(request: request), isFalse);
    });
  });

  Future<void> finishes(int n) async {
    for (var i = 0; i < n; i++) {
      await finish();
    }
  }

  group('after Not now on Pro', () {
    test('waits three days, then asks', () async {
      await finishes(2);
      await ReviewPrompt.proDeclined(now: day(0));
      expect(await askOn('1.4.0', at: 0), isFalse);
      expect(await askOn('1.4.0', at: 2), isFalse);
      expect(await askOn('1.4.0', at: 3), isTrue);
    });

    test('a refusal dated ahead (the clock was wrong) holds nothing', () async {
      await finishes(2);
      await ReviewPrompt.proDeclined(now: day(400));
      expect(await askOn('1.4.0', at: 0), isTrue);
    });
  });

  group('after buying Pro', () {
    test('asked in this version already: once in the next', () async {
      await finishes(2);
      expect(await askOn('1.4.0', at: 0), isTrue);
      await ReviewPrompt.proBought();
      await finish();
      expect(await askOn('1.5.0', at: 30), isFalse);
      await finish();
      expect(await askOn('1.4.0', at: 30), isFalse);
      expect(await askOn('1.5.0', at: 30), isTrue);
      await finish();
      expect(await askOn('1.6.0', at: 200), isFalse, reason: 'back to every 3');
    });

    test('takes the place of the first ask', () async {
      await finish();
      await ReviewPrompt.proBought();
      await finish();
      expect(await askOn('1.4.0', at: 0), isFalse);
      await finish();
      expect(await askOn('1.4.0', at: 0), isTrue);
    });

    test('an earlier Not now no longer holds it', () async {
      await ReviewPrompt.proDeclined(now: day(0));
      await ReviewPrompt.proBought();
      await finishes(2);
      expect(await askOn('1.4.0', at: 1), isTrue);
    });
  });

  group('long books', () {
    Future<void> read(int days, {int from = 0}) async {
      for (var i = 0; i < days; i++) {
        await ReviewPrompt.recordReadingDay(now: day(from + i));
      }
    }

    test('asks once, after five days of reading', () async {
      await read(4);
      await read(1, from: 3); // the same day again
      expect(await askOn('1.4.0', at: 4, moment: AskMoment.longBook), isFalse);
      await read(1, from: 9);
      expect(await askOn('1.4.0', at: 9), isFalse, reason: 'an end page counts finishes');
      expect(await askOn('1.4.0', at: 9, moment: AskMoment.longBook), isTrue);
      await read(9, from: 10);
      expect(await askOn('1.5.0', at: 200, moment: AskMoment.longBook), isFalse);
    });

    test('never for someone the finishes asked', () async {
      await finishes(2);
      expect(await askOn('1.4.0', at: 0), isTrue);
      await read(5);
      expect(await askOn('1.5.0', at: 200, moment: AskMoment.longBook), isFalse);
    });
  });

  test('four months between asks', () async {
    await finishes(2);
    expect(await askOn('1.4.0', at: 0), isTrue);
    await finishes(3);
    expect(await askOn('1.5.0', at: 119), isFalse);
    expect(await askOn('1.5.0', at: 119, moment: AskMoment.fullWeek), isFalse);
    expect(await askOn('1.5.0', at: 120), isTrue);
  });

  test('three asks a year at most, for a buyer too, and it stays due', () async {
    for (final (v, at) in [('1.4.0', 0), ('1.5.0', 120), ('1.6.0', 240)]) {
      await finishes(3);
      expect(await askOn(v, at: at), isTrue);
    }
    await ReviewPrompt.proBought();
    await finishes(2);
    expect(await askOn('1.7.0', at: 300), isFalse);
    expect(await askOn('1.7.0', at: 364), isFalse);
    expect(await askOn('1.7.0', at: 365), isTrue);
    expect(asked, 4);
  });

  test('buying again and again never makes it four in any 365 days', () async {
    final asks = <int>[];
    for (var d = 0; d < 3 * 365; d++) {
      if (d % 10 == 0) await ReviewPrompt.proBought();
      await finish();
      if (await askOn('1.${d ~/ 5}.0', at: d)) asks.add(d);
    }
    expect(asks.length, greaterThan(3));
    for (var i = 3; i < asks.length; i++) {
      expect(asks[i] - asks[i - 3], greaterThanOrEqualTo(365));
    }
  });

  test("nothing to show it: the ask isn't used up", () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dev.britannio.in_app_review');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var there = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestReview') asked++;
      return call.method == 'isAvailable' ? there : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await finishes(2);
    expect(await ReviewPrompt.maybeAsk(version: '1.4.0'), isFalse);
    there = true;
    expect(await ReviewPrompt.maybeAsk(version: '1.4.0'), isTrue);
    expect(asked, 1);
  });

  group('a full week in Stats', () {
    Future<bool> week(String version, int at) =>
        askOn(version, at: at, moment: AskMoment.fullWeek);

    test('asks once ever, with no finish needed', () async {
      expect(await week('1.4.0', 7), isTrue);
      expect(await week('1.4.0', 8), isFalse);
      expect(await week('1.5.0', 200), isFalse);
      await finishes(3);
      expect(await askOn('1.4.0', at: 9), isFalse, reason: 'same version');
      expect(await askOn('1.5.0', at: 200), isTrue);
    });

    test('shares the limits, and stays due', () async {
      await finishes(2);
      expect(await askOn('1.4.0', at: 0), isTrue);
      expect(await week('1.4.0', 7), isFalse);
      await ReviewPrompt.proDeclined(now: day(130));
      expect(await week('1.5.0', 131), isFalse);
      expect(await week('1.5.0', 133), isTrue);
    });
  });

  group('trouble', () {
    test('holds every ask for the rest of that day', () async {
      await finishes(2);
      await ReviewPrompt.trouble(now: day(0));
      expect(await askOn('1.4.0', at: 0), isFalse);
      expect(await askOn('1.4.0', at: 0, moment: AskMoment.fullWeek), isFalse);
      expect(await askOn('1.4.0', at: 1), isTrue);
    });

    test('a server lost every day is a trip to work, not trouble', () async {
      await finishes(2);
      await ReviewPrompt.serverLost(now: day(0));
      await ReviewPrompt.serverLost(now: day(0));
      expect(await askOn('1.4.0', at: 0), isFalse);
      // Friday to Monday, too.
      await ReviewPrompt.serverLost(now: day(3));
      expect(await askOn('1.4.0', at: 3), isTrue);
      await finishes(3);
      await ReviewPrompt.serverLost(now: day(130));
      expect(await askOn('1.5.0', at: 130), isFalse);
    });

    test('the personal build keeps nothing', () async {
      isStore = false;
      await ReviewPrompt.trouble(now: day(0));
      await ReviewPrompt.serverLost(now: day(0));
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    });
  });

  test('went to the review form by themselves: no ask in that version', () async {
    await finishes(2);
    await ReviewPrompt.recordPageVisit(version: '1.4.0');
    expect(await ReviewPrompt.visitedPage(version: '1.4.0'), isTrue);
    expect(await ReviewPrompt.visitedPage(version: '1.5.0'), isFalse);
    expect(await askOn('1.4.0', at: 0), isFalse);
    expect(await askOn('1.5.0', at: 30), isTrue);
  });
}
