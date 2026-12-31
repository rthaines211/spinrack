// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_words.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppWordsDe extends AppWords {
  AppWordsDe([String locale = 'de']) : super(locale);

  @override
  String get back => 'Zurück';

  @override
  String get close => 'Schließen';

  @override
  String get welcomeTitle => 'Deine Comics, griffbereit';

  @override
  String get welcomeLine =>
      'Verbinde den Server, auf dem sie liegen, oder öffne Dateien, die du schon hast.';

  @override
  String get welcomeLineServerOnly =>
      'Verbinde den Server, auf dem sie liegen.';

  @override
  String get connectServer => 'Server verbinden';

  @override
  String get pickFreeClassic => 'Kostenlosen Klassiker wählen';

  @override
  String get importFromFiles => 'Comics aus „Dateien“ importieren';

  @override
  String get importComics => 'Comics importieren';

  @override
  String get importShort => 'Import';

  @override
  String get importLooking => 'Comics werden gesucht';

  @override
  String importPage(int page, int pages) {
    return 'Seite $page von $pages wird importiert';
  }

  @override
  String importDownloading(int number, int total) {
    return '$number von $total wird geladen';
  }

  @override
  String importRunning(int number, int total) {
    return '$number von $total wird importiert';
  }

  @override
  String get importPickerFailed =>
      'Die Dateiauswahl konnte nicht geöffnet werden.';

  @override
  String get backToServer => 'Zurück zum Server';

  @override
  String get sampleTry => 'Beispielcomic ausprobieren';

  @override
  String get sampleCredit =>
      'Pepper&Carrot von David Revoy, CC BY 4.0, www.peppercarrot.com';

  @override
  String get sampleFailed =>
      'Der Beispielcomic konnte nicht hinzugefügt werden.';

  @override
  String cloudOpen(String cloud) {
    return '$cloud öffnen';
  }

  @override
  String get cloudOpenAny => 'Cloud-Speicher öffnen';

  @override
  String get cloudInstead =>
      'Kein Server? Lies aus deinem eigenen Cloud-Speicher.';

  @override
  String get serverAdd => 'Server hinzufügen';

  @override
  String get serverEdit => 'Server bearbeiten';

  @override
  String get serverAddress => 'Adresse';

  @override
  String get serverUsername => 'Benutzername';

  @override
  String get serverPassword => 'Passwort';

  @override
  String get serverApiKey => 'API-Schlüssel';

  @override
  String get serverOptional => 'Optional';

  @override
  String get serverProxyHint => 'Für einen Proxy mit eigener Anmeldung';

  @override
  String get serverUseLogin => 'Benutzername und Passwort verwenden';

  @override
  String get serverUseKey => 'API-Schlüssel verwenden';

  @override
  String get serverPasswordOnly => 'Nur Passwort verwenden';

  @override
  String get serverUsernameToo => 'Auch Benutzernamen verwenden';

  @override
  String get serverOpdsNote =>
      'Funktioniert mit BookOrbit, Calibre-Web und anderen OPDS-Katalogen. Bei BookOrbit meldest du dich mit einem OPDS-Benutzer aus dessen Einstellungen an.';

  @override
  String get serverScan => 'Code in LCS scannen';

  @override
  String get serverConnect => 'Verbinden';

  @override
  String get serverChecking => 'Wird geprüft …';

  @override
  String get serverTryHttp => 'http versuchen';

  @override
  String get openSettings => 'Einstellungen öffnen';

  @override
  String cameraOff(String app) {
    return '$app darf die Kamera nicht verwenden. Erlaube es in den Einstellungen oder gib die Adresse ein.';
  }

  @override
  String get cameraMissing =>
      'Die Kamera ist nicht verfügbar. Gib stattdessen die Adresse ein.';

  @override
  String get codeNotServer =>
      'Dieser Code ist keine Serveradresse. Scanne den Code, den LCS anzeigt.';

  @override
  String get loginWrong => 'Benutzername oder Passwort falsch';

  @override
  String get passwordWrong => 'Falsches Passwort';

  @override
  String get passwordNeeded => 'Dieser Server braucht ein Passwort';

  @override
  String opdsRefused(String address) {
    return 'Der Katalog unter $address braucht einen gültigen Benutzernamen und ein gültiges Passwort. Prüfe deine Anmeldedaten.';
  }

  @override
  String opdsFailed(String address) {
    return 'Unter $address konnte kein OPDS-Katalog geöffnet werden. Gib die OPDS-Katalogadresse aus den Einstellungen deines Servers ein und, falls nötig, deine Anmeldedaten.';
  }

  @override
  String signInFailed(String server, String address) {
    return 'Die Anmeldung bei $server unter $address ist fehlgeschlagen. Prüfe die Adresse und deine Anmeldedaten.';
  }

  @override
  String serverSilent(String address) {
    return 'Unter $address ist kein Server erreichbar. Prüfe die Adresse und ob der Server läuft.';
  }

  @override
  String get httpHint => 'Viele Server zu Hause nutzen http, nicht https.';

  @override
  String get httpWarning =>
      'Über http werden deine Anmeldedaten unverschlüsselt gesendet. Versuche es nur in einem Netzwerk, dem du vertraust.';

  @override
  String importFrom(String device) {
    return 'Von diesem $device, aus iCloud Drive, Dropbox, Google Drive oder OneDrive.';
  }

  @override
  String importLeavesPad(String device) {
    return 'Sie bleiben auf diesem $device, getrennt von deinem Server, und die Library wechselt zu ihnen. Zurück geht es über Settings, dann Servers.';
  }

  @override
  String importLeavesPhone(String device) {
    return 'Sie bleiben auf diesem $device, getrennt von deinem Server, und die Library wechselt zu ihnen. Zurück geht es über More, dann Servers.';
  }

  @override
  String get importChoose => 'Comics auswählen';

  @override
  String get importChooseLine =>
      'Eine oder mehrere CBZ-, CBR-, PDF- oder ePUB-Dateien.';

  @override
  String get importFolder => 'Ganzen Ordner importieren';

  @override
  String get importFolderLine =>
      'Kopiert einmalig alle Comics darin und in den Unterordnern. Comics, die du später hinzufügst, kommen nicht mit. Bei Google Drive und OneDrive kannst du eventuell nur einzelne Comics auswählen.';

  @override
  String get cloudHelp => 'Deine Cloud fehlt in „Dateien“?';

  @override
  String get cloudHelp1 => '1. Installiere ihre App und melde dich an.';

  @override
  String get cloudHelp2 => '2. Öffne die App „Dateien“ und dann „Durchsuchen“.';

  @override
  String get cloudHelp3 =>
      '3. Tippe auf die Taste „Mehr“ (drei Punkte) und dann auf „Bearbeiten“.';

  @override
  String get cloudHelp4 => '4. Schalte deine Cloud ein und tippe auf „Fertig“.';

  @override
  String get cloudHelp5 =>
      'Dropbox bleibt ausgeblendet, solange die App mit einem Code gesperrt ist.';

  @override
  String proIntro(String devices) {
    String _temp0 = intl.Intl.selectLogic(devices, {
      'android':
          'Mehr Möglichkeiten zu lesen, auf jedem deiner Smartphones und Tablets.',
      'other':
          'Mehr Möglichkeiten zu lesen, auf jedem deiner iPhones und iPads.',
    });
    return '$_temp0';
  }

  @override
  String proUnlockFor(String price) {
    return 'Freischalten für $price';
  }

  @override
  String get proUnlocked => 'Freigeschaltet';

  @override
  String get proNowUnlocked => 'SpinRack Pro ist freigeschaltet.';

  @override
  String proStoreAsking(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Preis wird bei Google Play abgefragt …',
      'other': 'Preis wird im App Store abgefragt …',
    });
    return '$_temp0';
  }

  @override
  String proCantReach(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Google Play ist nicht erreichbar. Bist du online?',
      'other': 'Der App Store ist nicht erreichbar. Bist du online?',
    });
    return '$_temp0';
  }

  @override
  String get tryAgain => 'Erneut versuchen';

  @override
  String get proPayOnce => 'Einmal zahlen. Nie ein Abo.';

  @override
  String get proWaiting =>
      'Warten auf Genehmigung. Danach wird Pro von selbst freigeschaltet.';

  @override
  String get proRestore => 'Käufe wiederherstellen';

  @override
  String get proNotNow => 'Nicht jetzt';

  @override
  String get proFree =>
      'Immer kostenlos: lesen, Comics importieren, Seiten aufbereiten und deine Leseposition mit Komga, Kavita oder LCS abgleichen.';

  @override
  String get proFuture => 'Ein Kauf gilt für alle künftigen Versionen.';

  @override
  String get proZoom => 'Geführter Zoom';

  @override
  String get proZoomLine => 'Jeder Comic, Panel für Panel';

  @override
  String get proZoomLineSpreads =>
      'Doppelseiten in Hälften, und Panels mit LCS';

  @override
  String get proZoomPicture =>
      'Geführter Zoom: Der Reader geht eine Seite Panel für Panel durch.';

  @override
  String proLocks(String unlock) {
    return 'Sperren mit $unlock';
  }

  @override
  String get proLocksPasscode => 'Sperren mit Code';

  @override
  String get proLocksLine => 'Blende jede Serie aus, bis du sie entsperrst';

  @override
  String get proPrivate => 'Privates Lesen';

  @override
  String get proPrivateLine => 'Kein Verlauf und keine Statistik';

  @override
  String get proWidgets => 'Widgets';

  @override
  String get proWidgetsLine => 'Für Home- und Sperrbildschirm';

  @override
  String get proDownloads => 'Unbegrenzte Downloads';

  @override
  String get proDownloadsLine =>
      'Nimm die Comics von deinem Server offline mit';

  @override
  String get proStats => 'Deine Woche als Comicseite';

  @override
  String get proStatsLine => 'Mit Streaks, Stunden und Verlauf';

  @override
  String get proCurl => 'Seitenbiegung';

  @override
  String get proCurlLine => 'Seiten blättern wie Papier';

  @override
  String get proServers => 'Mehr als ein Server';

  @override
  String get proServersLine => 'Zu Hause, bei der Arbeit, bei Freunden';

  @override
  String get proBuyFailed =>
      'Der Kauf konnte nicht gestartet werden. Versuche „Käufe wiederherstellen“.';

  @override
  String proBuyOffline(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'Google Play war nicht erreichbar. Prüfe deine Verbindung und versuche es noch einmal.',
      'other':
          'Der App Store war nicht erreichbar. Prüfe deine Verbindung und versuche es noch einmal.',
    });
    return '$_temp0';
  }

  @override
  String proRestoreFailed(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'Die Prüfung bei Google Play ist fehlgeschlagen. Versuche es noch einmal.',
      'other':
          'Die Prüfung im App Store ist fehlgeschlagen. Versuche es noch einmal.',
    });
    return '$_temp0';
  }

  @override
  String get proNothingToRestore => 'Kein Kauf zum Wiederherstellen.';

  @override
  String whyDownloadsUsed(int count) {
    return 'Deine $count kostenlosen Downloads sind aufgebraucht. Downloads gehören zu Pro.';
  }

  @override
  String whyDownloadTooMany(int left, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other:
          'Dieser Download hat $count Ausgaben, und du hast noch $left kostenlose Downloads. Hol dir Pro, um alle zu laden, oder lade Ausgaben einzeln aus der Liste.',
      one:
          'Dieser Download hat $count Ausgaben, und du hast noch $left kostenlosen Download. Hol dir Pro, um alle zu laden, oder lade Ausgaben einzeln aus der Liste.',
    );
    return '$_temp0';
  }

  @override
  String get whyDownloadLast =>
      'Das war dein letzter kostenloser Download. Mit Pro lädst du so viele, wie du willst.';

  @override
  String downloadsLeft(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'Wird geladen. Noch $left kostenlose Downloads.',
      one: 'Wird geladen. Noch $left kostenloser Download.',
    );
    return '$_temp0';
  }

  @override
  String get whyZoom => 'Der geführte Zoom gehört zu Pro.';

  @override
  String whyZoomOver(int count) {
    return 'Der geführte Zoom war für $count Ausgaben kostenlos. Er gehört zu Pro.';
  }

  @override
  String get whyZoomLast =>
      'Das war deine letzte kostenlose Ausgabe mit geführtem Zoom. Mit Pro bleibt er in jedem Comic an.';

  @override
  String get whyCurlOver =>
      'Die Seitenbiegung war für eine Ausgabe kostenlos. Sie gehört zu Pro.';

  @override
  String get whyCurlLast =>
      'Das war deine kostenlose Ausgabe mit Seitenbiegung. Mit Pro bleibt sie in jedem Comic.';

  @override
  String whyFinished(int count, String app) {
    return 'Du hast $count Comics in $app gelesen. Das bringt dir Pro.';
  }

  @override
  String get whyServers => 'Mit Pro hast du alle deine Server in einer App.';

  @override
  String get whyWidgets => 'Mit Pro zeigen die Widgets deine eigenen Comics.';

  @override
  String get whyPrivate =>
      'Lies mit Pro, ohne Verlauf oder Statistik zu speichern.';

  @override
  String whyLocks(String unlock) {
    return 'Verbirg Serien mit Pro hinter $unlock.';
  }

  @override
  String whyLocksOne(String unlock) {
    return 'Verbirg diese Serie mit Pro hinter $unlock.';
  }

  @override
  String get whyLocksPasscode => 'Verbirg Serien mit Pro hinter deinem Code.';

  @override
  String get whyLocksOnePasscode =>
      'Verbirg diese Serie mit Pro hinter deinem Code.';

  @override
  String get whyAlreadyPro =>
      'Du hast SpinRack Pro bereits. Du musst nichts kaufen.';

  @override
  String get whyOwned =>
      'Du hast SpinRack Pro schon gekauft. Tippe auf „Käufe wiederherstellen“, um es hier freizuschalten.';
}
