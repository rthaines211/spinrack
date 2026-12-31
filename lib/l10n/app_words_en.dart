// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_words.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppWordsEn extends AppWords {
  AppWordsEn([String locale = 'en']) : super(locale);

  @override
  String get back => 'Back';

  @override
  String get close => 'Close';

  @override
  String get welcomeTitle => 'Your comics, off the shelf';

  @override
  String get welcomeLine =>
      'Connect the server they live on, or open files you already have.';

  @override
  String get welcomeLineServerOnly => 'Connect the server they live on.';

  @override
  String get connectServer => 'Connect a server';

  @override
  String get pickFreeClassic => 'Pick a free classic';

  @override
  String get importFromFiles => 'Import comics from Files';

  @override
  String get importComics => 'Import comics';

  @override
  String get importShort => 'Import';

  @override
  String get importLooking => 'Looking for comics';

  @override
  String importPage(int page, int pages) {
    return 'Importing page $page of $pages';
  }

  @override
  String importDownloading(int number, int total) {
    return 'Downloading $number of $total';
  }

  @override
  String importRunning(int number, int total) {
    return 'Importing $number of $total';
  }

  @override
  String get importPickerFailed => 'Could not open the file picker.';

  @override
  String get backToServer => 'Back to server';

  @override
  String get sampleTry => 'Try a sample comic';

  @override
  String get sampleCredit =>
      'Pepper&Carrot by David Revoy, CC BY 4.0, www.peppercarrot.com';

  @override
  String get sampleFailed => 'Could not add the sample comic.';

  @override
  String cloudOpen(String cloud) {
    return 'Open $cloud';
  }

  @override
  String get cloudOpenAny => 'Open a cloud drive';

  @override
  String get cloudInstead => 'No server? Read from your own cloud drive.';

  @override
  String get serverAdd => 'Add server';

  @override
  String get serverEdit => 'Edit server';

  @override
  String get serverAddress => 'Address';

  @override
  String get serverUsername => 'Username';

  @override
  String get serverPassword => 'Password';

  @override
  String get serverApiKey => 'API key';

  @override
  String get serverOptional => 'Optional';

  @override
  String get serverProxyHint => 'For a proxy with its own login';

  @override
  String get serverUseLogin => 'Use username and password';

  @override
  String get serverUseKey => 'Use an API key';

  @override
  String get serverPasswordOnly => 'Use only a password';

  @override
  String get serverUsernameToo => 'Use a username too';

  @override
  String get serverOpdsNote =>
      'Works with BookOrbit, Calibre-Web and other OPDS catalogs. For BookOrbit, sign in with an OPDS user from its settings.';

  @override
  String get serverScan => 'Scan the code in LCS';

  @override
  String get serverConnect => 'Connect';

  @override
  String get serverChecking => 'Checking…';

  @override
  String get serverTryHttp => 'Try http';

  @override
  String get openSettings => 'Open Settings';

  @override
  String cameraOff(String app) {
    return 'Camera access is off for $app. Turn it on in Settings, or type the address.';
  }

  @override
  String get cameraMissing =>
      'The camera isn\'t available. Type the address instead.';

  @override
  String get codeNotServer =>
      'That code isn\'t a server address. Scan the one LCS shows.';

  @override
  String get loginWrong => 'Wrong username or password';

  @override
  String get passwordWrong => 'Wrong password';

  @override
  String get passwordNeeded => 'This server needs a password';

  @override
  String opdsRefused(String address) {
    return 'The catalog at $address needs a username and password it accepts. Check your login.';
  }

  @override
  String opdsFailed(String address) {
    return 'Couldn\'t open an OPDS catalog at $address. Enter the OPDS catalog address from your server\'s settings, and your login if it has one.';
  }

  @override
  String signInFailed(String server, String address) {
    return 'Couldn\'t sign in to $server at $address. Check the address and your login.';
  }

  @override
  String serverSilent(String address) {
    return 'Couldn\'t reach a server at $address. Check the address and that the server is running.';
  }

  @override
  String get httpHint => 'Many servers at home use http, not https.';

  @override
  String get httpWarning =>
      'Over http your login is sent unencrypted, so only try it on a network you trust.';

  @override
  String importFrom(String device) {
    return 'From this $device, iCloud Drive, Dropbox, Google Drive or OneDrive.';
  }

  @override
  String importLeavesPad(String device) {
    return 'They stay on this $device, apart from your server, and the Library switches to them. To go back, open Settings, then Servers.';
  }

  @override
  String importLeavesPhone(String device) {
    return 'They stay on this $device, apart from your server, and the Library switches to them. To go back, open More, then Servers.';
  }

  @override
  String get importChoose => 'Choose comics';

  @override
  String get importChooseLine => 'One or more CBZ, CBR, PDF or ePUB files.';

  @override
  String get importFolder => 'Import a whole folder';

  @override
  String get importFolderLine =>
      'Copies every comic in it, and in the folders inside it, once. Comics you add to it later don\'t come along. Google Drive and OneDrive may only let you choose comics.';

  @override
  String get cloudHelp => 'Don\'t see your cloud in Files?';

  @override
  String get cloudHelp1 => '1. Install its app and sign in.';

  @override
  String get cloudHelp2 => '2. Open the Files app, then Browse.';

  @override
  String get cloudHelp3 => '3. Tap the More button (three dots), then Edit.';

  @override
  String get cloudHelp4 => '4. Turn your cloud on and tap Done.';

  @override
  String get cloudHelp5 => 'Dropbox stays hidden while its app has a passcode.';

  @override
  String proIntro(String devices) {
    String _temp0 = intl.Intl.selectLogic(devices, {
      'android': 'More ways to read, on every phone and tablet you own.',
      'other': 'More ways to read, on every iPhone and iPad you own.',
    });
    return '$_temp0';
  }

  @override
  String proUnlockFor(String price) {
    return 'Unlock for $price';
  }

  @override
  String get proUnlocked => 'Unlocked';

  @override
  String get proNowUnlocked => 'SpinRack Pro is unlocked.';

  @override
  String proStoreAsking(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Asking Google Play for the price…',
      'other': 'Asking the App Store for the price…',
    });
    return '$_temp0';
  }

  @override
  String proCantReach(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Can\'t reach Google Play. Are you online?',
      'other': 'Can\'t reach the App Store. Are you online?',
    });
    return '$_temp0';
  }

  @override
  String get tryAgain => 'Try again';

  @override
  String get proPayOnce => 'Pay once. No subscription, ever.';

  @override
  String get proWaiting => 'Waiting for approval. Pro then unlocks by itself.';

  @override
  String get proRestore => 'Restore purchases';

  @override
  String get proNotNow => 'Not now';

  @override
  String get proFree =>
      'Always free: reading, importing comics, page cleanup, and syncing your place with Komga, Kavita or LCS.';

  @override
  String get proFuture => 'One purchase covers every future version.';

  @override
  String get proZoom => 'Guided zoom';

  @override
  String get proZoomLine => 'Every comic, one panel at a time';

  @override
  String get proZoomLineSpreads => 'Spreads in halves, and panels on LCS';

  @override
  String get proZoomPicture =>
      'Guided zoom: the reader steps through a page panel by panel.';

  @override
  String proLocks(String unlock) {
    return '$unlock locks';
  }

  @override
  String get proLocksPasscode => 'Passcode locks';

  @override
  String get proLocksLine => 'Hide any series until you unlock it';

  @override
  String get proPrivate => 'Private reading';

  @override
  String get proPrivateLine => 'No history and no stats';

  @override
  String get proWidgets => 'Widgets';

  @override
  String get proWidgetsLine => 'For your Home and Lock Screen';

  @override
  String get proDownloads => 'Unlimited downloads';

  @override
  String get proDownloadsLine => 'Take your server comics offline';

  @override
  String get proStats => 'Your week as a comic page';

  @override
  String get proStatsLine => 'With streaks, hours and history';

  @override
  String get proCurl => 'Page curl';

  @override
  String get proCurlLine => 'Pages turn like paper';

  @override
  String get proServers => 'More than one server';

  @override
  String get proServersLine => 'Home, work, a friend\'s';

  @override
  String get proBuyFailed =>
      'Couldn\'t start the purchase. Try Restore Purchases.';

  @override
  String proBuyOffline(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'Couldn\'t reach Google Play. Check your connection and try again.',
      'other':
          'Couldn\'t reach the App Store. Check your connection and try again.',
    });
    return '$_temp0';
  }

  @override
  String proRestoreFailed(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Couldn\'t check with Google Play. Try again.',
      'other': 'Couldn\'t check with the App Store. Try again.',
    });
    return '$_temp0';
  }

  @override
  String get proNothingToRestore => 'No purchase to restore.';

  @override
  String whyDownloadsUsed(int count) {
    return 'Your $count free downloads are used. Downloads are part of Pro.';
  }

  @override
  String whyDownloadTooMany(int left, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other:
          'This download has $count issues, and you have $left free downloads left. Get Pro to download them all, or download issues one at a time from the list.',
      one:
          'This download has $count issues, and you have $left free download left. Get Pro to download them all, or download issues one at a time from the list.',
    );
    return '$_temp0';
  }

  @override
  String get whyDownloadLast =>
      'That was your last free download. Pro downloads as many as you like.';

  @override
  String downloadsLeft(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'Downloading. $left free downloads left.',
      one: 'Downloading. $left free download left.',
    );
    return '$_temp0';
  }

  @override
  String get whyZoom => 'Guided zoom is part of Pro.';

  @override
  String whyZoomOver(int count) {
    return 'Guided zoom was free for $count issues. It is part of Pro.';
  }

  @override
  String get whyZoomLast =>
      'That was your last free issue of guided zoom. Pro keeps it on in every comic.';

  @override
  String get whyCurlOver =>
      'Page curl was free for one issue. It is part of Pro.';

  @override
  String get whyCurlLast =>
      'That was your free issue of page curl. Pro keeps it in every comic.';

  @override
  String whyFinished(int count, String app) {
    return 'You\'ve finished $count comics in $app. Here is what Pro adds.';
  }

  @override
  String get whyServers => 'Keep all your servers in one app with Pro.';

  @override
  String get whyWidgets => 'Put your own comics in the widgets with Pro.';

  @override
  String get whyPrivate => 'Read without saving history or stats, with Pro.';

  @override
  String whyLocks(String unlock) {
    return 'Hide series behind $unlock with Pro.';
  }

  @override
  String whyLocksOne(String unlock) {
    return 'Hide this series behind $unlock with Pro.';
  }

  @override
  String get whyLocksPasscode => 'Hide series behind your passcode with Pro.';

  @override
  String get whyLocksOnePasscode =>
      'Hide this series behind your passcode with Pro.';

  @override
  String get whyAlreadyPro =>
      'You already have SpinRack Pro. There is nothing to buy.';

  @override
  String get whyOwned =>
      'You already bought SpinRack Pro. Tap Restore Purchases to unlock it here.';
}
