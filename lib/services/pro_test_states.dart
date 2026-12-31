import 'package:shared_preferences/shared_preferences.dart';

import '../providers/pro_provider.dart';
import 'pro_offers.dart';
import 'review_prompt.dart';
import 'use_clock.dart';

/// The personal build acts like the App Store app from its next launch.
const actAsStoreKey = 'test_act_as_store';

/// What the app remembers about tries, offers and rating asks. Not the
/// purchase itself.
const _remembered = [
  'zoom_trial_comics', 'zoom_trial_comic', 'zoom_sample_started',
  'zoom_trial_offer_shown', 'curl_trial_comics', 'curl_trial_offer_shown',
  'free_downloads', 'free_downloads_landed', //
  'pro_offer_seen_at', 'pro_wanted_feature', 'pro_offer_after_finish_shown',
  'pro_offer_after_finish_feature', 'pro_offer_after_finish_count',
  'pro_offer_later_shown', 'pro_asked_to_buy_at', 'pro_found_said',
  'pro_offer_passed_trial', 'pro_offer_passed_finish',
  'review_finished_count', 'review_finished_ids', 'review_prompt_asked',
  'review_asked_version', 'review_asked_at_count', usedKey,
];

/// Puts the app where a check needs it. Each starts from a new reader and
/// sets one thing, so two never mix.
enum ProTestState {
  fresh('New reader', 'Nothing tried, offered or asked yet'),
  firstMinutes('First ten minutes', 'From the next launch: no offers by themselves'),
  lastZoom('Last free zoom comic', 'The next comic opened is the third'),
  zoomOver('Free zoom used up', 'The next comic opened offers Pro'),
  curlOver('Free curl used up', 'Page curl then offers Pro'),
  lastDownload('One free download left', 'The next download offers Pro'),
  noDownloads('No free downloads left', 'Downloads then ask for Pro'),
  finishOffer('Pro page after the next comic', 'Finish one, then close it'),
  laterOffer('Pro note after the next comic', 'Finish one, then close it'),
  passedLine('Free zoom line passed with Next', 'Close any comic: the Pro page'),
  passedPage('Pro page passed with Next', 'Close any comic: the Pro page'),
  rating('Rating ask at the next end page', 'TestFlight never shows it');

  final String title, note;
  const ProTestState(this.title, this.note);

  Future<void> apply(SharedPreferences prefs) async {
    for (final key in _remembered) {
      await prefs.remove(key);
    }
    // Everyone but a new reader is past the first minutes.
    if (this != fresh) {
      await prefs.setInt(usedKey,
          this == ProTestState.firstMinutes ? 0 : 1 << 20);
    }
    List<String> made(int n) => [for (var i = 0; i < n; i++) 'test-$i'];
    switch (this) {
      case fresh || ProTestState.firstMinutes:
        break;
      case lastZoom:
        await prefs.setStringList(zoomTrialKey, made(zoomTrialIssues - 1));
      case zoomOver:
        await prefs.setStringList(zoomTrialKey, made(zoomTrialIssues));
      case curlOver:
        await prefs.setStringList(curlTrialKey, made(curlTrialIssues));
      case lastDownload:
        await prefs.setStringList(freeDownloadsKey, made(freeDownloads - 1));
      case noDownloads:
        await prefs.setStringList(freeDownloadsKey, made(freeDownloads));
      case finishOffer:
        await _finished(prefs, finishOfferAfter - 1);
      case laterOffer:
        await _finished(prefs, laterOfferAfter - 1);
        await prefs.setBool('pro_offer_after_finish_shown', true);
      case passedLine:
        await prefs.setStringList(zoomTrialKey, made(zoomTrialIssues));
        await prefs.setBool('zoom_trial_offer_shown', true);
        await prefs.setString('pro_offer_passed_trial', 'zoom');
      case passedPage:
        await _finished(prefs, finishOfferAfter);
        await prefs.setInt('pro_offer_passed_finish', 1);
      case rating:
        await prefs.setInt('review_finished_count', ReviewPrompt.firstAsk - 1);
    }
  }

  /// [n] comics finished, with the rating asked in this version.
  static Future<void> _finished(SharedPreferences prefs, int n) async {
    await prefs.setInt('review_finished_count', n);
    await prefs.setString('review_asked_version', 'test');
    // Far enough on that no rating comes in the way.
    await prefs.setInt('review_asked_at_count', n);
  }
}
