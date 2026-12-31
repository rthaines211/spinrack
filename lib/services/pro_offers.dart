import 'package:shared_preferences/shared_preferences.dart';

import '../config/flavor.dart';
import '../config/platform.dart';
import 'device_lock.dart';
import 'review_prompt.dart';
import 'use_clock.dart';
import 'widgets/widget_store.dart' show hasWidgets;

/// What Pro unlocks, in the order its page lists them.
enum ProFeature { zoom, locks, private, widgets, downloads, stats, curl, servers }

/// The one limit on Pro offers nobody asked for: after any of them, and after
/// the Pro page however it was opened, none for this long. An offer that comes
/// up in that time is left out, not used up. What a tap opens has no limit,
/// and neither has a line that sits in a page or a menu.
const offerRest = Duration(days: 3);
const _seenKey = 'pro_offer_seen_at';

/// The time, for tests to move.
DateTime Function() offerClock = DateTime.now;

/// Whether an offer nobody asked for may show now: not in the first ten
/// minutes of use either, however fast someone flips through comics.
bool mayOffer(SharedPreferences prefs) {
  if (!settledIn(prefs)) return false;
  final at = prefs.getInt(_seenKey);
  if (at == null) return true;
  final since = offerClock().difference(DateTime.fromMillisecondsSinceEpoch(at));
  // A time ahead of now is from a clock that was wrong: it holds nothing.
  return since.isNegative || since >= offerRest;
}

/// An offer, or the Pro page, is on screen.
void offerSeen(SharedPreferences prefs) =>
    prefs.setInt(_seenKey, offerClock().millisecondsSinceEpoch);

const _wantedKey = 'pro_wanted_feature';

/// The person tapped something that [feature] is needed for.
void noteWanted(SharedPreferences prefs, ProFeature feature) =>
    prefs.setString(_wantedKey, feature.name);

/// Finished issues before the general Pro offer: one after the first rating
/// ask, so the two don't land on the same issue.
const finishOfferAfter = 3;

/// Finished issues before the second and last one, a note with another feature.
const laterOfferAfter = 10;

/// The second never comes sooner than this many issues after the first.
const _laterOfferGap = 5;

const _finishOfferKey = 'pro_offer_after_finish_shown';
const _firstFeatureKey = 'pro_offer_after_finish_feature';
const _firstCountKey = 'pro_offer_after_finish_count';
const _laterOfferKey = 'pro_offer_later_shown';

/// The two general offers after a finished issue.
enum FinishOffer {
  /// The Pro page.
  page,

  /// A note that goes away by itself, for who left the page without buying.
  note,
}

/// The offer the [count]th finished issue makes, whatever the limit says.
FinishOffer? _finishOfferAt(SharedPreferences prefs, int count) {
  if (!(prefs.getBool(_finishOfferKey) ?? false)) {
    return count >= finishOfferAfter ? FinishOffer.page : null;
  }
  if (prefs.getBool(_laterOfferKey) ?? false) return null;
  final first = prefs.getInt(_firstCountKey) ?? finishOfferAfter;
  return count >= laterOfferAfter && count >= first + _laterOfferGap
      ? FinishOffer.note
      : null;
}

/// Without Pro, on leaving a finished issue: the general offer to make now, or
/// null. Each comes once, and marks itself as used here.
FinishOffer? takeFinishOffer(SharedPreferences prefs, {required bool pro}) {
  if (!isStore || pro || !mayOffer(prefs)) return null;
  final count = ReviewPrompt.finishedCount(prefs);
  final offer = _finishOfferAt(prefs, count);
  if (offer == null) return null;
  if (offer == FinishOffer.page) {
    prefs.setBool(_finishOfferKey, true);
    prefs.setInt(_firstCountKey, count);
  } else {
    prefs.setBool(_laterOfferKey, true);
  }
  offerSeen(prefs);
  return offer;
}

/// An offer that sits on the end page: a line, and the feature its Pro page
/// leads with.
typedef EndOffer = ({String text, ProFeature feature});

const _passedTrialKey = 'pro_offer_passed_trial';
const _trialDone = 'done';
const _passedFinishKey = 'pro_offer_passed_finish';

/// The line about the end of [feature]'s free issues was on the end page, and
/// the person went on to the next issue. It comes back once, as the Pro page,
/// the first time they leave the reader after [offerRest].
void passTrialOffer(SharedPreferences prefs, ProFeature feature) {
  if (prefs.getString(_passedTrialKey) == null) {
    prefs.setString(_passedTrialKey, feature.name);
  }
}

/// The person opened that line, so it wasn't passed over: it doesn't come back.
void trialOfferOpened(SharedPreferences prefs) =>
    prefs.setString(_passedTrialKey, _trialDone);

/// The feature whose line comes back as the Pro page now, on leaving the
/// reader, or null. Once.
ProFeature? takePassedTrial(SharedPreferences prefs, {required bool pro}) {
  if (!isStore || pro || !mayOffer(prefs)) return null;
  final feature =
      ProFeature.values.asNameMap()[prefs.getString(_passedTrialKey)];
  if (feature == null) return null;
  trialOfferOpened(prefs);
  // They do close the reader, so the general offer can wait for that too.
  if ((prefs.getInt(_passedFinishKey) ?? 0) > 1) {
    prefs.setInt(_passedFinishKey, 1);
  }
  offerSeen(prefs);
  return feature;
}

/// Next issues tapped past the first general offer before it stops waiting
/// for the reader to be closed, and is a line on the end page instead.
const passedFinishLimit = 10;

/// Went on to the next issue where closing would have made the first general
/// offer. Next never makes it: it would come between two issues.
void passFinishOffer(SharedPreferences prefs) {
  if (!mayOffer(prefs) ||
      _finishOfferAt(prefs, ReviewPrompt.finishedCount(prefs)) !=
          FinishOffer.page) {
    return;
  }
  prefs.setInt(_passedFinishKey, (prefs.getInt(_passedFinishKey) ?? 0) + 1);
}

/// [takeFinishOffer] on leaving an issue part way: only for who passed it with
/// Next, because everyone else gets it at the end of an issue.
FinishOffer? takePassedFinish(SharedPreferences prefs, {required bool pro}) =>
    (prefs.getInt(_passedFinishKey) ?? 0) > 0 &&
            !(prefs.getBool(_finishOfferKey) ?? false)
        ? takeFinishOffer(prefs, pro: pro)
        : null;

/// The first general offer as a line on the end page, for who always taps Next
/// and is never seen to close the reader; or null. Used up only with [take].
EndOffer? passedFinishLine(SharedPreferences prefs,
    {required bool server, required bool zoomOffered, required bool take}) {
  if (!isStore ||
      (prefs.getInt(_passedFinishKey) ?? 0) < passedFinishLimit ||
      (prefs.getBool(_finishOfferKey) ?? false) ||
      !mayOffer(prefs)) {
    return null;
  }
  if (take && takeFinishOffer(prefs, pro: false) == null) return null;
  final feature = finishFeature(prefs, FinishOffer.page,
      server: server, days: 0, zoomOffered: zoomOffered);
  return (text: proLine(feature), feature: feature);
}

/// Whether the next finished issue makes a general offer.
bool finishOfferNear(SharedPreferences prefs) =>
    _finishOfferAt(prefs, ReviewPrompt.finishedCount(prefs) + 1) != null;

/// Reading days in the last week that make someone a daily reader.
const dailyReaderDays = 5;

/// The feature [offer] leads with, from what the person does: what they last
/// reached for, then downloads for who reads from a server ([server]), then
/// stats for who read on [dailyReaderDays] of the last seven days ([days]).
/// The second offer never repeats the first.
ProFeature finishFeature(SharedPreferences prefs, FinishOffer offer,
    {required bool server, required int days, required bool zoomOffered}) {
  final wanted = ProFeature.values.asNameMap()[prefs.getString(_wantedKey)];
  final first = offer == FinishOffer.page
      ? null
      // An older version's offer named nothing, and led with zoom.
      : ProFeature.values.asNameMap()[prefs.getString(_firstFeatureKey)] ??
          ProFeature.zoom;
  final feature = [
    ?wanted,
    if (server) ProFeature.downloads,
    if (days >= dailyReaderDays) ProFeature.stats,
    // Not again once the end of its free issues has offered it.
    if (!zoomOffered) ProFeature.zoom,
    if (hasWidgets) ProFeature.widgets,
    ProFeature.stats,
    ProFeature.zoom,
  ].firstWhere((f) => f != first);
  if (offer == FinishOffer.page) {
    prefs.setString(_firstFeatureKey, feature.name);
  }
  return feature;
}

/// What Pro does for [feature], in a sentence.
String proLine(ProFeature feature) => switch (feature) {
      ProFeature.zoom => onDevicePanels
          ? 'Pro reads every comic one panel at a time.'
          : 'Pro zooms into every spread, half by half.',
      ProFeature.locks => canLockSeries
          ? 'Pro hides any series until you unlock it.'
          : 'Here is what Pro adds.',
      ProFeature.private => 'Pro reads without keeping history or stats.',
      ProFeature.widgets => 'Pro puts your comic on your Home Screen.',
      ProFeature.downloads => 'Pro downloads as many comics as you like.',
      ProFeature.stats => 'Pro draws your week of reading as a comic page.',
      ProFeature.curl => 'Pro turns every page like paper.',
      ProFeature.servers => 'Pro connects all your servers.',
    };
