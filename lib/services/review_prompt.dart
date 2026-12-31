import 'package:in_app_review/in_app_review.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/flavor.dart';
import '../config/platform.dart';

/// The good moment a rating is asked at.
enum AskMoment {
  /// The end page of a finished issue.
  finish,

  /// A long book closed part way. Asks only someone who was never asked and
  /// has read on [ReviewPrompt.steadyDays] days.
  longBook,

  /// All seven days of the week drawn in Stats. Asks for this once ever.
  fullWeek,
}

/// Asks for an App Store rating after the reader has finished [firstAsk]
/// issues, then at most once per app version, after [askAgain] more.
/// Apple's dialog caps itself at 3 a year and may not show at all when
/// asked, so a later version asks again rather than never. The same cap is
/// kept here ([yearlyAsks]), so an ask Apple would drop isn't used up.
class ReviewPrompt {
  // 2: few new readers finish many issues in their first weeks, and it is one
  // before the general Pro offer (finishOfferAfter).
  static const firstAsk = 2;
  static const askAgain = 3;

  /// Finished issues between buying Pro and the ask.
  static const afterPro = 2;

  /// Reading days that make up for never reaching an end page.
  static const steadyDays = 5;

  /// No ask this soon after Pro was turned down.
  static const quiet = Duration(days: 3);
  static const yearlyAsks = 3;

  /// Between two asks, so that the year's three aren't used up in its first
  /// weeks. Not for the ask after buying Pro.
  static const gap = Duration(days: 120);
  static const _year = Duration(days: 365);

  /// SpinRack's id on the App Store.
  static const appStoreId = '6831270255';
  static const _countKey = 'review_finished_count';
  // 1.0.7 and earlier: asked once ever. Read only, to carry that ask over.
  static const _askedKey = 'review_prompt_asked';
  static const _askedVersionKey = 'review_asked_version';
  static const _askedAtCountKey = 'review_asked_at_count';
  static const _finishedIdsKey = 'review_finished_ids';
  static const _askTimesKey = 'review_ask_times';
  static const _declinedKey = 'review_pro_declined_at';
  static const _boughtAtCountKey = 'review_pro_bought_at_count';
  static const _daysKey = 'review_reading_days';
  static const _weekKey = 'review_full_week_asked';
  static const _troubleKey = 'review_trouble_day';
  static const _lostKey = 'review_server_lost_day';
  static const _visitedKey = 'review_page_version';

  static String _day(DateTime t) => '${t.year}-${t.month}-${t.day}';

  /// Counts [issueKey] (source id + comic id) as finished, once: a re-read
  /// doesn't count again. Counts from older versions are kept.
  // ponytail: one prefs entry per finished issue; fine for thousands.
  static Future<void> recordFinish(String issueKey) async {
    final p = await SharedPreferences.getInstance();
    final ids = p.getStringList(_finishedIdsKey) ?? const <String>[];
    if (ids.contains(issueKey)) return;
    await p.setStringList(_finishedIdsKey, [...ids, issueKey]);
    await p.setInt(_countKey, (p.getInt(_countKey) ?? 0) + 1);
  }

  static int finishedCount(SharedPreferences p) => p.getInt(_countKey) ?? 0;

  /// Pro was turned down: no favor is asked for the next [quiet] days.
  static Future<void> proDeclined({DateTime? now}) async => (await SharedPreferences
          .getInstance())
      .setInt(_declinedKey, (now ?? DateTime.now()).millisecondsSinceEpoch);

  /// Pro was bought (not restored): the ask waits for [afterPro] more
  /// finished issues. A version that asked already doesn't ask again: then
  /// it comes in the next one, with no more to finish.
  static Future<void> proBought() async {
    final p = await SharedPreferences.getInstance();
    await p.remove(_declinedKey);
    await p.setInt(_boughtAtCountKey, finishedCount(p));
  }

  /// A day with some reading in it, for those who never reach an end page
  /// (see [maybeAsk]'s [steady]). Only days are kept, no comic.
  static Future<void> recordReadingDay({DateTime? now}) async {
    final p = await SharedPreferences.getInstance();
    final days = p.getStringList(_daysKey) ?? const <String>[];
    final t = now ?? DateTime.now();
    final day = _day(t);
    if (days.length >= steadyDays || days.contains(day)) return;
    await p.setStringList(_daysKey, [...days, day]);
  }

  /// Something went wrong for the reader (an import failed, the app came back
  /// from a crash): nothing is asked for the rest of the day.
  static Future<void> trouble({DateTime? now}) async {
    if (!isStore) return;
    final p = await SharedPreferences.getInstance();
    await p.setString(_troubleKey, _day(now ?? DateTime.now()));
  }

  /// The server stopped answering. Trouble too, but not when it did so in the
  /// three days before: that is someone who takes the iPad away from home,
  /// and who would never be asked.
  static Future<void> serverLost({DateTime? now}) async {
    if (!isStore) return;
    final p = await SharedPreferences.getInstance();
    final t = now ?? DateTime.now(), today = _day(t);
    final last = p.getString(_lostKey);
    if (last == today) return;
    await p.setString(_lostKey, today);
    final routine = [
      for (var i = 1; i <= 3; i++) _day(DateTime(t.year, t.month, t.day - i)),
    ].contains(last);
    if (!routine) await trouble(now: t);
  }

  /// Shows the rating dialog when it's due. Call it on the end page of a
  /// finished issue, never mid-page and never from a button: Apple may show
  /// nothing, and asks not to be called from a tap.
  ///
  /// Not on a day with [trouble], nor in a version whose review form the
  /// person went to by themselves ([recordPageVisit]). It stays due.
  ///
  /// True when it asked. [request], [version] and [now] are for tests.
  static Future<bool> maybeAsk(
      {AskMoment moment = AskMoment.finish,
      Future<void> Function()? request,
      String? version,
      DateTime? now}) async {
    if (!isStore) return false; // the personal build isn't on the App Store
    if (isMac) return false; // nor is the Mac app
    final p = await SharedPreferences.getInstance();
    final count = finishedCount(p);
    var askedVersion = p.getString(_askedVersionKey);
    var askedAt = p.getInt(_askedAtCountKey) ?? 0;
    if (askedVersion == null && (p.getBool(_askedKey) ?? false)) {
      // Asked by 1.0.7 or earlier, at a count it didn't keep: count from now.
      askedVersion = '';
      askedAt = count;
      await p.setString(_askedVersionKey, askedVersion);
      await p.setInt(_askedAtCountKey, askedAt);
    }
    final current = version ?? await _appVersion();
    final boughtAt = p.getInt(_boughtAtCountKey);
    if (askedVersion == current || p.getString(_visitedKey) == current) {
      return false;
    }
    final due = switch (moment) {
      AskMoment.longBook => askedVersion == null &&
          (p.getStringList(_daysKey)?.length ?? 0) >= steadyDays,
      AskMoment.fullWeek => !(p.getBool(_weekKey) ?? false),
      AskMoment.finish => count >=
          (boughtAt != null
              ? boughtAt + afterPro
              : askedVersion == null
                  ? firstAsk
                  : askedAt + askAgain),
    };
    if (!due) return false;

    final time = now ?? DateTime.now();
    if (p.getString(_troubleKey) == _day(time)) return false;
    // A time ahead of now is from a clock that was wrong: it holds nothing.
    Duration? since(int? ms) {
      if (ms == null) return null;
      final d = time.difference(DateTime.fromMillisecondsSinceEpoch(ms));
      return d.isNegative ? null : d;
    }

    final asks = [
      for (final ms in p.getStringList(_askTimesKey) ?? const <String>[])
        if (since(int.tryParse(ms)) case final d? when d < _year) ms,
    ];
    if (asks.length >= yearlyAsks) return false;
    final buyer = moment == AskMoment.finish && boughtAt != null;
    if (!buyer && asks.isNotEmpty && since(int.parse(asks.last))! < gap) {
      return false;
    }
    if (since(p.getInt(_declinedKey)) case final d? when d < quiet) {
      return false;
    }

    final review = InAppReview.instance;
    // Not used up when there is nothing to show it.
    if (request == null && !await review.isAvailable()) return false;
    await p.setString(_askedVersionKey, current);
    await p.setInt(_askedAtCountKey, count);
    await p.setStringList(_askTimesKey, [...asks, '${time.millisecondsSinceEpoch}']);
    await p.remove(_boughtAtCountKey);
    if (moment == AskMoment.fullWeek) await p.setBool(_weekKey, true);
    await (request ?? review.requestReview)();
    return true;
  }

  /// Opens the App Store at SpinRack's review form. For a button: unlike
  /// [maybeAsk], this always shows something.
  static Future<void> openReviewPage() =>
      InAppReview.instance.openStoreListing(appStoreId: appStoreId);

  /// The person went to the review form from a button in this version.
  static Future<void> recordPageVisit({String? version}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_visitedKey, version ?? await _appVersion());
  }

  static Future<bool> visitedPage({String? version}) async {
    final visited =
        (await SharedPreferences.getInstance()).getString(_visitedKey);
    return visited != null && visited == (version ?? await _appVersion());
  }

  static Future<String> _appVersion() async {
    try {
      return (await PackageInfo.fromPlatform()).version;
    } catch (_) {
      return ''; // no plugin (tests): treated as one unchanging version
    }
  }
}
