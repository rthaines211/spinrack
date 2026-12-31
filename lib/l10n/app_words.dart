import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_words_de.dart';
import 'app_words_en.dart';
import 'app_words_es.dart';
import 'app_words_fr.dart';
import 'app_words_pt.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppWords
/// returned by `AppWords.of(context)`.
///
/// Applications need to include `AppWords.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_words.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppWords.localizationsDelegates,
///   supportedLocales: AppWords.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppWords.supportedLocales
/// property.
abstract class AppWords {
  AppWords(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppWords? of(BuildContext context) {
    return Localizations.of<AppWords>(context, AppWords);
  }

  static const LocalizationsDelegate<AppWords> delegate = _AppWordsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('pt'),
  ];

  /// VoiceOver name of the back arrow.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// VoiceOver name of the X that closes a page.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// Heading of the first screen, in big comic lettering. At most 3 short lines. A play on taking a comic off the shelf; it need not be literal. The lines are set tight, so keep accents out of the second and third.
  ///
  /// In en, this message translates to:
  /// **'Your comics, off the shelf'**
  String get welcomeTitle;

  /// Under welcomeTitle. "They" are the comics.
  ///
  /// In en, this message translates to:
  /// **'Connect the server they live on, or open files you already have.'**
  String get welcomeLine;

  /// welcomeLine where files can't be opened (Android).
  ///
  /// In en, this message translates to:
  /// **'Connect the server they live on.'**
  String get welcomeLineServerOnly;

  /// Main button of the first screen. Keep it short.
  ///
  /// In en, this message translates to:
  /// **'Connect a server'**
  String get connectServer;

  /// Button: opens a shelf of free, very old comics.
  ///
  /// In en, this message translates to:
  /// **'Pick a free classic'**
  String get pickFreeClassic;

  /// Button. Files is Apple's Files app: use its name in this language.
  ///
  /// In en, this message translates to:
  /// **'Import comics from Files'**
  String get importFromFiles;

  /// Button, and the heading of the sheet it opens.
  ///
  /// In en, this message translates to:
  /// **'Import comics'**
  String get importComics;

  /// The same button where there is room for one word.
  ///
  /// In en, this message translates to:
  /// **'Import'**
  String get importShort;

  /// On the import button while it looks through a folder.
  ///
  /// In en, this message translates to:
  /// **'Looking for comics'**
  String get importLooking;

  /// On the import button, for a PDF.
  ///
  /// In en, this message translates to:
  /// **'Importing page {page} of {pages}'**
  String importPage(int page, int pages);

  /// On the import button: comic 2 of 5 is coming from a cloud drive.
  ///
  /// In en, this message translates to:
  /// **'Downloading {number} of {total}'**
  String importDownloading(int number, int total);

  /// On the import button: comic 2 of 5.
  ///
  /// In en, this message translates to:
  /// **'Importing {number} of {total}'**
  String importRunning(int number, int total);

  /// A note at the foot of the screen.
  ///
  /// In en, this message translates to:
  /// **'Could not open the file picker.'**
  String get importPickerFailed;

  /// Button in the note after an import: shows the server's comics again.
  ///
  /// In en, this message translates to:
  /// **'Back to server'**
  String get backToServer;

  /// Button: opens the free comic that comes with the app.
  ///
  /// In en, this message translates to:
  /// **'Try a sample comic'**
  String get sampleTry;

  /// The credit the sample comic's license asks for. Translate only "by".
  ///
  /// In en, this message translates to:
  /// **'Pepper&Carrot by David Revoy, CC BY 4.0, www.peppercarrot.com'**
  String get sampleCredit;

  /// A note at the foot of the screen.
  ///
  /// In en, this message translates to:
  /// **'Could not add the sample comic.'**
  String get sampleFailed;

  /// Button. {cloud} is Dropbox, OneDrive or Google Drive.
  ///
  /// In en, this message translates to:
  /// **'Open {cloud}'**
  String cloudOpen(String cloud);

  /// Button, and the heading of the list of cloud drives it opens.
  ///
  /// In en, this message translates to:
  /// **'Open a cloud drive'**
  String get cloudOpenAny;

  /// Under the server form, over the cloud button.
  ///
  /// In en, this message translates to:
  /// **'No server? Read from your own cloud drive.'**
  String get cloudInstead;

  /// Heading of the server form.
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get serverAdd;

  /// Heading of the server form, for a server already added.
  ///
  /// In en, this message translates to:
  /// **'Edit server'**
  String get serverEdit;

  /// Field: the server's web address.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get serverAddress;

  /// Field.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get serverUsername;

  /// Field.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get serverPassword;

  /// Field. Komga and Kavita call it this.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get serverApiKey;

  /// Gray text in an empty field that can stay empty.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get serverOptional;

  /// Gray text in the empty Username field: only needed when a proxy in front of the server asks for one.
  ///
  /// In en, this message translates to:
  /// **'For a proxy with its own login'**
  String get serverProxyHint;

  /// Link: switches the form from an API key.
  ///
  /// In en, this message translates to:
  /// **'Use username and password'**
  String get serverUseLogin;

  /// Link: switches the form from a username and password.
  ///
  /// In en, this message translates to:
  /// **'Use an API key'**
  String get serverUseKey;

  /// Link: takes the Username field away.
  ///
  /// In en, this message translates to:
  /// **'Use only a password'**
  String get serverPasswordOnly;

  /// Link: adds the Username field to the Password field.
  ///
  /// In en, this message translates to:
  /// **'Use a username too'**
  String get serverUsernameToo;

  /// Under the form. BookOrbit and Calibre-Web are other people's servers.
  ///
  /// In en, this message translates to:
  /// **'Works with BookOrbit, Calibre-Web and other OPDS catalogs. For BookOrbit, sign in with an OPDS user from its settings.'**
  String get serverOpdsNote;

  /// Button: opens the camera. LCS is our Mac app, which shows a QR code.
  ///
  /// In en, this message translates to:
  /// **'Scan the code in LCS'**
  String get serverScan;

  /// Main button of the server form.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get serverConnect;

  /// The same button while the server is being tried.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get serverChecking;

  /// Button under an error: tries the address again over http instead of https.
  ///
  /// In en, this message translates to:
  /// **'Try http'**
  String get serverTryHttp;

  /// Link: opens the device's Settings app.
  ///
  /// In en, this message translates to:
  /// **'Open Settings'**
  String get openSettings;

  /// Error. {app} is SpinRack.
  ///
  /// In en, this message translates to:
  /// **'Camera access is off for {app}. Turn it on in Settings, or type the address.'**
  String cameraOff(String app);

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The camera isn\'t available. Type the address instead.'**
  String get cameraMissing;

  /// Error after scanning some other QR code.
  ///
  /// In en, this message translates to:
  /// **'That code isn\'t a server address. Scan the one LCS shows.'**
  String get codeNotServer;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Wrong username or password'**
  String get loginWrong;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Wrong password'**
  String get passwordWrong;

  /// Shown as the Password field appears.
  ///
  /// In en, this message translates to:
  /// **'This server needs a password'**
  String get passwordNeeded;

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'The catalog at {address} needs a username and password it accepts. Check your login.'**
  String opdsRefused(String address);

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open an OPDS catalog at {address}. Enter the OPDS catalog address from your server\'s settings, and your login if it has one.'**
  String opdsFailed(String address);

  /// Error. {server} is Komga or Kavita.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t sign in to {server} at {address}. Check the address and your login.'**
  String signInFailed(String server, String address);

  /// Error.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach a server at {address}. Check the address and that the server is running.'**
  String serverSilent(String address);

  /// Follows signInFailed or opdsFailed, over the Try http button.
  ///
  /// In en, this message translates to:
  /// **'Many servers at home use http, not https.'**
  String get httpHint;

  /// Follows httpHint. A safety warning: keep it plain.
  ///
  /// In en, this message translates to:
  /// **'Over http your login is sent unencrypted, so only try it on a network you trust.'**
  String get httpWarning;

  /// Under the heading Import comics. {device} is iPad or iPhone.
  ///
  /// In en, this message translates to:
  /// **'From this {device}, iCloud Drive, Dropbox, Google Drive or OneDrive.'**
  String importFrom(String device);

  /// Before an import beside a server, on an iPad. Settings, Servers and Library are places in SpinRack, still in English: change them here when those screens are translated.
  ///
  /// In en, this message translates to:
  /// **'They stay on this {device}, apart from your server, and the Library switches to them. To go back, open Settings, then Servers.'**
  String importLeavesPad(String device);

  /// importLeavesPad on an iPhone, where the way back is More.
  ///
  /// In en, this message translates to:
  /// **'They stay on this {device}, apart from your server, and the Library switches to them. To go back, open More, then Servers.'**
  String importLeavesPhone(String device);

  /// Main choice on the import sheet.
  ///
  /// In en, this message translates to:
  /// **'Choose comics'**
  String get importChoose;

  /// Under importChoose.
  ///
  /// In en, this message translates to:
  /// **'One or more CBZ, CBR, PDF or ePUB files.'**
  String get importChooseLine;

  /// Second choice on the import sheet.
  ///
  /// In en, this message translates to:
  /// **'Import a whole folder'**
  String get importFolder;

  /// Under importFolder.
  ///
  /// In en, this message translates to:
  /// **'Copies every comic in it, and in the folders inside it, once. Comics you add to it later don\'t come along. Google Drive and OneDrive may only let you choose comics.'**
  String get importFolderLine;

  /// A tap opens the steps cloudHelp1 to cloudHelp5.
  ///
  /// In en, this message translates to:
  /// **'Don\'t see your cloud in Files?'**
  String get cloudHelp;

  /// No description provided for @cloudHelp1.
  ///
  /// In en, this message translates to:
  /// **'1. Install its app and sign in.'**
  String get cloudHelp1;

  /// Browse is a tab in Apple's Files app: use Apple's word.
  ///
  /// In en, this message translates to:
  /// **'2. Open the Files app, then Browse.'**
  String get cloudHelp2;

  /// In Apple's Files app: use Apple's words.
  ///
  /// In en, this message translates to:
  /// **'3. Tap the More button (three dots), then Edit.'**
  String get cloudHelp3;

  /// Done is Apple's word in the Files app.
  ///
  /// In en, this message translates to:
  /// **'4. Turn your cloud on and tap Done.'**
  String get cloudHelp4;

  /// No description provided for @cloudHelp5.
  ///
  /// In en, this message translates to:
  /// **'Dropbox stays hidden while its app has a passcode.'**
  String get cloudHelp5;

  /// Under the heading SpinRack Pro.
  ///
  /// In en, this message translates to:
  /// **'{devices, select, android{More ways to read, on every phone and tablet you own.} other{More ways to read, on every iPhone and iPad you own.}}'**
  String proIntro(String devices);

  /// The buy button, in big lettering. {price} comes from the store with its currency.
  ///
  /// In en, this message translates to:
  /// **'Unlock for {price}'**
  String proUnlockFor(String price);

  /// In place of the buy button once Pro is bought.
  ///
  /// In en, this message translates to:
  /// **'Unlocked'**
  String get proUnlocked;

  /// A note as the Pro page closes.
  ///
  /// In en, this message translates to:
  /// **'SpinRack Pro is unlocked.'**
  String get proNowUnlocked;

  /// In place of the buy button, for a moment.
  ///
  /// In en, this message translates to:
  /// **'{store, select, play{Asking Google Play for the price…} other{Asking the App Store for the price…}}'**
  String proStoreAsking(String store);

  /// Over the button tryAgain, when the price didn't come.
  ///
  /// In en, this message translates to:
  /// **'{store, select, play{Can\'t reach Google Play. Are you online?} other{Can\'t reach the App Store. Are you online?}}'**
  String proCantReach(String store);

  /// Main button, in big lettering: asks for the price again.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// Under the buy button. A promise about money: keep both halves.
  ///
  /// In en, this message translates to:
  /// **'Pay once. No subscription, ever.'**
  String get proPayOnce;

  /// In place of proPayOnce while a parent has to approve the purchase (Apple's Ask to Buy).
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval. Pro then unlocks by itself.'**
  String get proWaiting;

  /// Link: brings back Pro bought before. Use Apple's usual words.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get proRestore;

  /// Link: closes the Pro page.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get proNotNow;

  /// At the foot of the Pro page, above proFuture. What never needs Pro. Page cleanup trims empty borders and sharpens soft scans; it doesn't change color.
  ///
  /// In en, this message translates to:
  /// **'Always free: reading, importing comics, page cleanup, and syncing your place with Komga, Kavita or LCS.'**
  String get proFree;

  /// At the foot of the Pro page. A promise about money.
  ///
  /// In en, this message translates to:
  /// **'One purchase covers every future version.'**
  String get proFuture;

  /// Feature: the reader moves over a page panel by panel.
  ///
  /// In en, this message translates to:
  /// **'Guided zoom'**
  String get proZoom;

  /// Under proZoom.
  ///
  /// In en, this message translates to:
  /// **'Every comic, one panel at a time'**
  String get proZoomLine;

  /// proZoomLine on Android. A spread is one picture over two pages.
  ///
  /// In en, this message translates to:
  /// **'Spreads in halves, and panels on LCS'**
  String get proZoomLineSpreads;

  /// What VoiceOver says for the moving picture of guided zoom.
  ///
  /// In en, this message translates to:
  /// **'Guided zoom: the reader steps through a page panel by panel.'**
  String get proZoomPicture;

  /// Feature. {unlock} is Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'{unlock} locks'**
  String proLocks(String unlock);

  /// proLocks on a device with neither: the device's own passcode.
  ///
  /// In en, this message translates to:
  /// **'Passcode locks'**
  String get proLocksPasscode;

  /// Under proLocks.
  ///
  /// In en, this message translates to:
  /// **'Hide any series until you unlock it'**
  String get proLocksLine;

  /// Feature: reading without leaving a trace.
  ///
  /// In en, this message translates to:
  /// **'Private reading'**
  String get proPrivate;

  /// Under proPrivate.
  ///
  /// In en, this message translates to:
  /// **'No history and no stats'**
  String get proPrivateLine;

  /// Feature.
  ///
  /// In en, this message translates to:
  /// **'Widgets'**
  String get proWidgets;

  /// Under proWidgets. Use Apple's names for the two screens.
  ///
  /// In en, this message translates to:
  /// **'For your Home and Lock Screen'**
  String get proWidgetsLine;

  /// Feature.
  ///
  /// In en, this message translates to:
  /// **'Unlimited downloads'**
  String get proDownloads;

  /// Under proDownloads.
  ///
  /// In en, this message translates to:
  /// **'Take your server comics offline'**
  String get proDownloadsLine;

  /// Feature: reading statistics drawn as a comic page.
  ///
  /// In en, this message translates to:
  /// **'Your week as a comic page'**
  String get proStats;

  /// Under proStats. A streak is days of reading in a row.
  ///
  /// In en, this message translates to:
  /// **'With streaks, hours and history'**
  String get proStatsLine;

  /// Feature: the page bends as it turns.
  ///
  /// In en, this message translates to:
  /// **'Page curl'**
  String get proCurl;

  /// Under proCurl.
  ///
  /// In en, this message translates to:
  /// **'Pages turn like paper'**
  String get proCurlLine;

  /// Feature.
  ///
  /// In en, this message translates to:
  /// **'More than one server'**
  String get proServers;

  /// Under proServers: whose servers they may be.
  ///
  /// In en, this message translates to:
  /// **'Home, work, a friend\'s'**
  String get proServersLine;

  /// A note. Restore Purchases is the link proRestore: use the same words.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start the purchase. Try Restore Purchases.'**
  String get proBuyFailed;

  /// A note.
  ///
  /// In en, this message translates to:
  /// **'{store, select, play{Couldn\'t reach Google Play. Check your connection and try again.} other{Couldn\'t reach the App Store. Check your connection and try again.}}'**
  String proBuyOffline(String store);

  /// A note.
  ///
  /// In en, this message translates to:
  /// **'{store, select, play{Couldn\'t check with Google Play. Try again.} other{Couldn\'t check with the App Store. Try again.}}'**
  String proRestoreFailed(String store);

  /// A note.
  ///
  /// In en, this message translates to:
  /// **'No purchase to restore.'**
  String get proNothingToRestore;

  /// At the top of the Pro page: why it opened. So are all the why… lines. {count} is 3.
  ///
  /// In en, this message translates to:
  /// **'Your {count} free downloads are used. Downloads are part of Pro.'**
  String whyDownloadsUsed(int count);

  /// {count} is always 2 or more. An issue is one comic of a series.
  ///
  /// In en, this message translates to:
  /// **'{left, plural, one{This download has {count} issues, and you have {left} free download left. Get Pro to download them all, or download issues one at a time from the list.} other{This download has {count} issues, and you have {left} free downloads left. Get Pro to download them all, or download issues one at a time from the list.}}'**
  String whyDownloadTooMany(int left, int count);

  /// No description provided for @whyDownloadLast.
  ///
  /// In en, this message translates to:
  /// **'That was your last free download. Pro downloads as many as you like.'**
  String get whyDownloadLast;

  /// A note as a free download starts.
  ///
  /// In en, this message translates to:
  /// **'{left, plural, one{Downloading. {left} free download left.} other{Downloading. {left} free downloads left.}}'**
  String downloadsLeft(int left);

  /// No description provided for @whyZoom.
  ///
  /// In en, this message translates to:
  /// **'Guided zoom is part of Pro.'**
  String get whyZoom;

  /// {count} is 3.
  ///
  /// In en, this message translates to:
  /// **'Guided zoom was free for {count} issues. It is part of Pro.'**
  String whyZoomOver(int count);

  /// No description provided for @whyZoomLast.
  ///
  /// In en, this message translates to:
  /// **'That was your last free issue of guided zoom. Pro keeps it on in every comic.'**
  String get whyZoomLast;

  /// No description provided for @whyCurlOver.
  ///
  /// In en, this message translates to:
  /// **'Page curl was free for one issue. It is part of Pro.'**
  String get whyCurlOver;

  /// No description provided for @whyCurlLast.
  ///
  /// In en, this message translates to:
  /// **'That was your free issue of page curl. Pro keeps it in every comic.'**
  String get whyCurlLast;

  /// {count} is 3 or more. {app} is SpinRack.
  ///
  /// In en, this message translates to:
  /// **'You\'ve finished {count} comics in {app}. Here is what Pro adds.'**
  String whyFinished(int count, String app);

  /// No description provided for @whyServers.
  ///
  /// In en, this message translates to:
  /// **'Keep all your servers in one app with Pro.'**
  String get whyServers;

  /// No description provided for @whyWidgets.
  ///
  /// In en, this message translates to:
  /// **'Put your own comics in the widgets with Pro.'**
  String get whyWidgets;

  /// No description provided for @whyPrivate.
  ///
  /// In en, this message translates to:
  /// **'Read without saving history or stats, with Pro.'**
  String get whyPrivate;

  /// {unlock} is Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Hide series behind {unlock} with Pro.'**
  String whyLocks(String unlock);

  /// {unlock} is Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Hide this series behind {unlock} with Pro.'**
  String whyLocksOne(String unlock);

  /// whyLocks on a device with neither.
  ///
  /// In en, this message translates to:
  /// **'Hide series behind your passcode with Pro.'**
  String get whyLocksPasscode;

  /// whyLocksOne on a device with neither.
  ///
  /// In en, this message translates to:
  /// **'Hide this series behind your passcode with Pro.'**
  String get whyLocksOnePasscode;

  /// After tapping Pro on the App Store.
  ///
  /// In en, this message translates to:
  /// **'You already have SpinRack Pro. There is nothing to buy.'**
  String get whyAlreadyPro;

  /// After tapping Pro on the App Store. Restore Purchases is the link proRestore: use the same words.
  ///
  /// In en, this message translates to:
  /// **'You already bought SpinRack Pro. Tap Restore Purchases to unlock it here.'**
  String get whyOwned;
}

class _AppWordsDelegate extends LocalizationsDelegate<AppWords> {
  const _AppWordsDelegate();

  @override
  Future<AppWords> load(Locale locale) {
    return SynchronousFuture<AppWords>(lookupAppWords(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['de', 'en', 'es', 'fr', 'pt'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppWordsDelegate old) => false;
}

AppWords lookupAppWords(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppWordsDe();
    case 'en':
      return AppWordsEn();
    case 'es':
      return AppWordsEs();
    case 'fr':
      return AppWordsFr();
    case 'pt':
      return AppWordsPt();
  }

  throw FlutterError(
    'AppWords.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
