// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_words.dart';

// ignore_for_file: type=lint

/// The translations for French (`fr`).
class AppWordsFr extends AppWords {
  AppWordsFr([String locale = 'fr']) : super(locale);

  @override
  String get back => 'Retour';

  @override
  String get close => 'Fermer';

  @override
  String get welcomeTitle => 'Vos comics, sous la main';

  @override
  String get welcomeLine =>
      'Connectez le serveur où ils se trouvent, ou ouvrez des fichiers que vous avez déjà.';

  @override
  String get welcomeLineServerOnly =>
      'Connectez le serveur où ils se trouvent.';

  @override
  String get connectServer => 'Connecter un serveur';

  @override
  String get pickFreeClassic => 'Choisir un classique gratuit';

  @override
  String get importFromFiles => 'Importer des comics depuis Fichiers';

  @override
  String get importComics => 'Importer des comics';

  @override
  String get importShort => 'Importer';

  @override
  String get importLooking => 'Recherche de comics';

  @override
  String importPage(int page, int pages) {
    return 'Importation de la page $page sur $pages';
  }

  @override
  String importDownloading(int number, int total) {
    return 'Téléchargement de $number sur $total';
  }

  @override
  String importRunning(int number, int total) {
    return 'Importation de $number sur $total';
  }

  @override
  String get importPickerFailed =>
      'Impossible d\'ouvrir le sélecteur de fichiers.';

  @override
  String get backToServer => 'Retour au serveur';

  @override
  String get sampleTry => 'Essayer un comic d\'exemple';

  @override
  String get sampleCredit =>
      'Pepper&Carrot par David Revoy, CC BY 4.0, www.peppercarrot.com';

  @override
  String get sampleFailed => 'Impossible d\'ajouter le comic d\'exemple.';

  @override
  String cloudOpen(String cloud) {
    return 'Ouvrir $cloud';
  }

  @override
  String get cloudOpenAny => 'Ouvrir un espace cloud';

  @override
  String get cloudInstead =>
      'Pas de serveur ? Lisez depuis votre propre espace cloud.';

  @override
  String get serverAdd => 'Ajouter un serveur';

  @override
  String get serverEdit => 'Modifier le serveur';

  @override
  String get serverAddress => 'Adresse';

  @override
  String get serverUsername => 'Nom d\'utilisateur';

  @override
  String get serverPassword => 'Mot de passe';

  @override
  String get serverApiKey => 'Clé d\'API';

  @override
  String get serverOptional => 'Facultatif';

  @override
  String get serverProxyHint => 'Pour un proxy avec sa propre connexion';

  @override
  String get serverUseLogin =>
      'Utiliser un nom d\'utilisateur et un mot de passe';

  @override
  String get serverUseKey => 'Utiliser une clé d\'API';

  @override
  String get serverPasswordOnly => 'Utiliser seulement un mot de passe';

  @override
  String get serverUsernameToo => 'Utiliser aussi un nom d\'utilisateur';

  @override
  String get serverOpdsNote =>
      'Fonctionne avec BookOrbit, Calibre-Web et d\'autres catalogues OPDS. Pour BookOrbit, connectez-vous avec un utilisateur OPDS créé dans ses réglages.';

  @override
  String get serverScan => 'Scanner le code dans LCS';

  @override
  String get serverConnect => 'Se connecter';

  @override
  String get serverChecking => 'Vérification…';

  @override
  String get serverTryHttp => 'Essayer http';

  @override
  String get openSettings => 'Ouvrir Réglages';

  @override
  String cameraOff(String app) {
    return 'L\'accès à l\'appareil photo est désactivé pour $app. Activez-le dans Réglages, ou saisissez l\'adresse.';
  }

  @override
  String get cameraMissing =>
      'L\'appareil photo n\'est pas disponible. Saisissez plutôt l\'adresse.';

  @override
  String get codeNotServer =>
      'Ce code n\'est pas une adresse de serveur. Scannez celui que LCS affiche.';

  @override
  String get loginWrong => 'Nom d\'utilisateur ou mot de passe incorrect';

  @override
  String get passwordWrong => 'Mot de passe incorrect';

  @override
  String get passwordNeeded => 'Ce serveur demande un mot de passe';

  @override
  String opdsRefused(String address) {
    return 'Le catalogue à l\'adresse $address demande un nom d\'utilisateur et un mot de passe valides. Vérifiez vos identifiants.';
  }

  @override
  String opdsFailed(String address) {
    return 'Impossible d\'ouvrir un catalogue OPDS à l\'adresse $address. Saisissez l\'adresse du catalogue OPDS indiquée dans les réglages de votre serveur, et vos identifiants s\'il en demande.';
  }

  @override
  String signInFailed(String server, String address) {
    return 'Impossible de se connecter à $server à l\'adresse $address. Vérifiez l\'adresse et vos identifiants.';
  }

  @override
  String serverSilent(String address) {
    return 'Aucun serveur ne répond à l\'adresse $address. Vérifiez l\'adresse et que le serveur est en marche.';
  }

  @override
  String get httpHint =>
      'À la maison, beaucoup de serveurs utilisent http et non https.';

  @override
  String get httpWarning =>
      'Avec http, vos identifiants sont envoyés sans chiffrement : n\'essayez que sur un réseau de confiance.';

  @override
  String importFrom(String device) {
    return 'Depuis cet $device, iCloud Drive, Dropbox, Google Drive ou OneDrive.';
  }

  @override
  String importLeavesPad(String device) {
    return 'Ils restent sur cet $device, à part de votre serveur, et Library passe à ces comics. Pour revenir, ouvrez Settings, puis Servers.';
  }

  @override
  String importLeavesPhone(String device) {
    return 'Ils restent sur cet $device, à part de votre serveur, et Library passe à ces comics. Pour revenir, ouvrez More, puis Servers.';
  }

  @override
  String get importChoose => 'Choisir des comics';

  @override
  String get importChooseLine =>
      'Un ou plusieurs fichiers CBZ, CBR, PDF ou ePUB.';

  @override
  String get importFolder => 'Importer un dossier entier';

  @override
  String get importFolderLine =>
      'Copie une seule fois tous les comics du dossier et de ses sous-dossiers. Ceux que vous y ajoutez plus tard ne suivent pas. Google Drive et OneDrive ne permettent parfois que de choisir des comics.';

  @override
  String get cloudHelp => 'Votre cloud n\'apparaît pas dans Fichiers ?';

  @override
  String get cloudHelp1 => '1. Installez son app et connectez-vous.';

  @override
  String get cloudHelp2 => '2. Ouvrez l\'app Fichiers, puis Explorer.';

  @override
  String get cloudHelp3 =>
      '3. Touchez le bouton Plus (trois points), puis Modifier.';

  @override
  String get cloudHelp4 => '4. Activez votre cloud et touchez OK.';

  @override
  String get cloudHelp5 =>
      'Dropbox reste masqué tant que son app est protégée par un code.';

  @override
  String proIntro(String devices) {
    String _temp0 = intl.Intl.selectLogic(devices, {
      'android':
          'Plus de façons de lire, sur tous vos téléphones et tablettes.',
      'other': 'Plus de façons de lire, sur tous vos iPhone et iPad.',
    });
    return '$_temp0';
  }

  @override
  String proUnlockFor(String price) {
    return 'Débloquer pour $price';
  }

  @override
  String get proUnlocked => 'Débloqué';

  @override
  String get proNowUnlocked => 'SpinRack Pro est débloqué.';

  @override
  String proStoreAsking(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Demande du prix à Google Play…',
      'other': 'Demande du prix à l\'App Store…',
    });
    return '$_temp0';
  }

  @override
  String proCantReach(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Impossible de joindre Google Play. Êtes-vous en ligne ?',
      'other': 'Impossible de joindre l\'App Store. Êtes-vous en ligne ?',
    });
    return '$_temp0';
  }

  @override
  String get tryAgain => 'Réessayer';

  @override
  String get proPayOnce => 'Un seul paiement. Jamais d\'abonnement.';

  @override
  String get proWaiting =>
      'En attente d\'approbation. Pro se débloquera ensuite tout seul.';

  @override
  String get proRestore => 'Restaurer les achats';

  @override
  String get proNotNow => 'Pas maintenant';

  @override
  String get proFree =>
      'Toujours gratuit : la lecture, l\'importation de comics, le nettoyage des pages et la synchronisation de votre progression avec Komga, Kavita ou LCS.';

  @override
  String get proFuture => 'Un seul achat couvre toutes les versions futures.';

  @override
  String get proZoom => 'Zoom guidé';

  @override
  String get proZoomLine => 'Tous vos comics, case par case';

  @override
  String get proZoomLineSpreads =>
      'Doubles pages par moitiés, et cases avec LCS';

  @override
  String get proZoomPicture =>
      'Zoom guidé : le lecteur parcourt une page case par case.';

  @override
  String proLocks(String unlock) {
    return 'Verrouillage par $unlock';
  }

  @override
  String get proLocksPasscode => 'Verrouillage par code';

  @override
  String get proLocksLine =>
      'Masquez une série jusqu\'à ce que vous la déverrouilliez';

  @override
  String get proPrivate => 'Lecture privée';

  @override
  String get proPrivateLine => 'Ni historique ni statistiques';

  @override
  String get proWidgets => 'Widgets';

  @override
  String get proWidgetsLine =>
      'Pour l\'écran d\'accueil et l\'écran verrouillé';

  @override
  String get proDownloads => 'Téléchargements illimités';

  @override
  String get proDownloadsLine =>
      'Emportez les comics de votre serveur hors ligne';

  @override
  String get proStats => 'Votre semaine en planche de comic';

  @override
  String get proStatsLine => 'Avec jours d\'affilée, heures et historique';

  @override
  String get proCurl => 'Page qui se courbe';

  @override
  String get proCurlLine => 'Les pages se tournent comme du papier';

  @override
  String get proServers => 'Plus d\'un serveur';

  @override
  String get proServersLine => 'Maison, travail, chez des amis';

  @override
  String get proBuyFailed =>
      'Impossible de lancer l\'achat. Essayez « Restaurer les achats ».';

  @override
  String proBuyOffline(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'Impossible de joindre Google Play. Vérifiez votre connexion et réessayez.',
      'other':
          'Impossible de joindre l\'App Store. Vérifiez votre connexion et réessayez.',
    });
    return '$_temp0';
  }

  @override
  String proRestoreFailed(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Impossible de vérifier auprès de Google Play. Réessayez.',
      'other': 'Impossible de vérifier auprès de l\'App Store. Réessayez.',
    });
    return '$_temp0';
  }

  @override
  String get proNothingToRestore => 'Aucun achat à restaurer.';

  @override
  String whyDownloadsUsed(int count) {
    return 'Vos $count téléchargements gratuits sont utilisés. Les téléchargements font partie de Pro.';
  }

  @override
  String whyDownloadTooMany(int left, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other:
          'Ce téléchargement compte $count numéros, et il vous reste $left téléchargements gratuits. Passez à Pro pour tous les télécharger, ou téléchargez les numéros un par un depuis la liste.',
      one:
          'Ce téléchargement compte $count numéros, et il vous reste $left téléchargement gratuit. Passez à Pro pour tous les télécharger, ou téléchargez les numéros un par un depuis la liste.',
    );
    return '$_temp0';
  }

  @override
  String get whyDownloadLast =>
      'C\'était votre dernier téléchargement gratuit. Avec Pro, téléchargez autant que vous voulez.';

  @override
  String downloadsLeft(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'Téléchargement en cours. Encore $left téléchargements gratuits.',
      one: 'Téléchargement en cours. Encore $left téléchargement gratuit.',
    );
    return '$_temp0';
  }

  @override
  String get whyZoom => 'Le zoom guidé fait partie de Pro.';

  @override
  String whyZoomOver(int count) {
    return 'Le zoom guidé était gratuit pour $count numéros. Il fait partie de Pro.';
  }

  @override
  String get whyZoomLast =>
      'C\'était votre dernier numéro gratuit avec le zoom guidé. Pro le garde activé dans tous vos comics.';

  @override
  String get whyCurlOver =>
      'La page qui se courbe était gratuite pour un numéro. Elle fait partie de Pro.';

  @override
  String get whyCurlLast =>
      'C\'était votre numéro gratuit avec la page qui se courbe. Pro la garde dans tous vos comics.';

  @override
  String whyFinished(int count, String app) {
    return 'Vous avez terminé $count comics dans $app. Voici ce que Pro ajoute.';
  }

  @override
  String get whyServers =>
      'Gardez tous vos serveurs dans une seule app avec Pro.';

  @override
  String get whyWidgets =>
      'Affichez vos propres comics dans les widgets avec Pro.';

  @override
  String get whyPrivate =>
      'Lisez sans enregistrer d\'historique ni de statistiques, avec Pro.';

  @override
  String whyLocks(String unlock) {
    return 'Masquez des séries derrière $unlock avec Pro.';
  }

  @override
  String whyLocksOne(String unlock) {
    return 'Masquez cette série derrière $unlock avec Pro.';
  }

  @override
  String get whyLocksPasscode =>
      'Masquez des séries derrière votre code avec Pro.';

  @override
  String get whyLocksOnePasscode =>
      'Masquez cette série derrière votre code avec Pro.';

  @override
  String get whyAlreadyPro =>
      'Vous avez déjà SpinRack Pro. Il n\'y a rien à acheter.';

  @override
  String get whyOwned =>
      'Vous avez déjà acheté SpinRack Pro. Touchez « Restaurer les achats » pour le débloquer ici.';
}
