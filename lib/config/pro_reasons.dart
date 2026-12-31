import '../l10n/app_words.dart';
import '../providers/pro_provider.dart';
import '../services/device_lock.dart' show yourPasscode;
import '../services/purchase_intent_service.dart';
import '../services/widgets/widget_links.dart' show widgetsArePro;
import '../widgets/pro_sheet.dart' show freeDownloadsUsed;
import '../widgets/series_lock.dart' show locksArePro, privateReadingIsPro;

/// Why the Pro page opened, in the app's language. The callers of `requirePro`
/// and `showProSheet` pass it in English, some from screens that aren't
/// translated yet, so the page looks it up here. A reason that isn't here shows
/// as it came. [unlock] is what opens this device, as in [locksArePro].
String proReason(AppWords words, String reason, {required String unlock}) {
  final passcode = unlock == yourPasscode;
  return switch (reason) {
    freeDownloadsUsed => words.whyDownloadsUsed(freeDownloads),
    'Guided zoom is part of Pro.' => words.whyZoom,
    zoomTrialOver => words.whyZoomOver(zoomTrialIssues),
    zoomTrialLast => words.whyZoomLast,
    curlTrialOver => words.whyCurlOver,
    curlTrialLast => words.whyCurlLast,
    widgetsArePro => words.whyWidgets,
    privateReadingIsPro => words.whyPrivate,
    alreadyPro => words.whyAlreadyPro,
    ownedNotRestored => words.whyOwned,
    _ when reason == locksArePro(unlock) =>
      passcode ? words.whyLocksPasscode : words.whyLocks(unlock),
    _ when reason == locksArePro(unlock, one: true) =>
      passcode ? words.whyLocksOnePasscode : words.whyLocksOne(unlock),
    _ => reason,
  };
}
