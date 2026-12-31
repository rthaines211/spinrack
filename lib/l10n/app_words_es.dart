// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_words.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppWordsEs extends AppWords {
  AppWordsEs([String locale = 'es']) : super(locale);

  @override
  String get back => 'Atrás';

  @override
  String get close => 'Cerrar';

  @override
  String get welcomeTitle => 'Tus cómics, siempre a mano';

  @override
  String get welcomeLine =>
      'Conecta el servidor donde están o abre archivos que ya tienes.';

  @override
  String get welcomeLineServerOnly => 'Conecta el servidor donde están.';

  @override
  String get connectServer => 'Conectar un servidor';

  @override
  String get pickFreeClassic => 'Elegir un clásico gratis';

  @override
  String get importFromFiles => 'Importar cómics desde Archivos';

  @override
  String get importComics => 'Importar cómics';

  @override
  String get importShort => 'Importar';

  @override
  String get importLooking => 'Buscando cómics';

  @override
  String importPage(int page, int pages) {
    return 'Importando la página $page de $pages';
  }

  @override
  String importDownloading(int number, int total) {
    return 'Descargando $number de $total';
  }

  @override
  String importRunning(int number, int total) {
    return 'Importando $number de $total';
  }

  @override
  String get importPickerFailed => 'No se pudo abrir el selector de archivos.';

  @override
  String get backToServer => 'Volver al servidor';

  @override
  String get sampleTry => 'Probar un cómic de muestra';

  @override
  String get sampleCredit =>
      'Pepper&Carrot de David Revoy, CC BY 4.0, www.peppercarrot.com';

  @override
  String get sampleFailed => 'No se pudo agregar el cómic de muestra.';

  @override
  String cloudOpen(String cloud) {
    return 'Abrir $cloud';
  }

  @override
  String get cloudOpenAny => 'Abrir una nube';

  @override
  String get cloudInstead => '¿No tienes servidor? Lee desde tu propia nube.';

  @override
  String get serverAdd => 'Agregar servidor';

  @override
  String get serverEdit => 'Editar servidor';

  @override
  String get serverAddress => 'Dirección';

  @override
  String get serverUsername => 'Usuario';

  @override
  String get serverPassword => 'Contraseña';

  @override
  String get serverApiKey => 'Clave de API';

  @override
  String get serverOptional => 'Opcional';

  @override
  String get serverProxyHint => 'Para un proxy con su propio acceso';

  @override
  String get serverUseLogin => 'Usar usuario y contraseña';

  @override
  String get serverUseKey => 'Usar una clave de API';

  @override
  String get serverPasswordOnly => 'Usar solo una contraseña';

  @override
  String get serverUsernameToo => 'Usar también un usuario';

  @override
  String get serverOpdsNote =>
      'Funciona con BookOrbit, Calibre-Web y otros catálogos OPDS. En BookOrbit, inicia sesión con un usuario OPDS de su configuración.';

  @override
  String get serverScan => 'Escanear el código en LCS';

  @override
  String get serverConnect => 'Conectar';

  @override
  String get serverChecking => 'Comprobando…';

  @override
  String get serverTryHttp => 'Probar con http';

  @override
  String get openSettings => 'Abrir Configuración';

  @override
  String cameraOff(String app) {
    return '$app no tiene acceso a la cámara. Actívalo en Configuración o escribe la dirección.';
  }

  @override
  String get cameraMissing =>
      'La cámara no está disponible. Escribe la dirección.';

  @override
  String get codeNotServer =>
      'Ese código no es la dirección de un servidor. Escanea el que muestra LCS.';

  @override
  String get loginWrong => 'Usuario o contraseña incorrectos';

  @override
  String get passwordWrong => 'Contraseña incorrecta';

  @override
  String get passwordNeeded => 'Este servidor necesita una contraseña';

  @override
  String opdsRefused(String address) {
    return 'El catálogo en $address necesita un usuario y una contraseña válidos. Revisa tus datos de acceso.';
  }

  @override
  String opdsFailed(String address) {
    return 'No se pudo abrir un catálogo OPDS en $address. Escribe la dirección del catálogo OPDS que aparece en la configuración de tu servidor, y tus datos de acceso si los pide.';
  }

  @override
  String signInFailed(String server, String address) {
    return 'No se pudo iniciar sesión en $server en $address. Revisa la dirección y tus datos de acceso.';
  }

  @override
  String serverSilent(String address) {
    return 'No se pudo contactar un servidor en $address. Revisa la dirección y que el servidor esté encendido.';
  }

  @override
  String get httpHint => 'Muchos servidores domésticos usan http, no https.';

  @override
  String get httpWarning =>
      'Con http, tus datos de acceso se envían sin cifrar, así que pruébalo solo en una red de confianza.';

  @override
  String importFrom(String device) {
    return 'Desde este $device, iCloud Drive, Dropbox, Google Drive u OneDrive.';
  }

  @override
  String importLeavesPad(String device) {
    return 'Se quedan en este $device, aparte de tu servidor, y Library cambia a ellos. Para volver, abre Settings y luego Servers.';
  }

  @override
  String importLeavesPhone(String device) {
    return 'Se quedan en este $device, aparte de tu servidor, y Library cambia a ellos. Para volver, abre More y luego Servers.';
  }

  @override
  String get importChoose => 'Elegir cómics';

  @override
  String get importChooseLine => 'Uno o más archivos CBZ, CBR, PDF o ePUB.';

  @override
  String get importFolder => 'Importar una carpeta completa';

  @override
  String get importFolderLine =>
      'Copia una sola vez todos los cómics que contiene, también los de sus subcarpetas. Los que agregues después no se incluyen. Es posible que Google Drive y OneDrive solo te dejen elegir cómics.';

  @override
  String get cloudHelp => '¿No ves tu nube en Archivos?';

  @override
  String get cloudHelp1 => '1. Instala su app e inicia sesión.';

  @override
  String get cloudHelp2 => '2. Abre la app Archivos y luego Explorar.';

  @override
  String get cloudHelp3 => '3. Toca el botón Más (tres puntos) y luego Editar.';

  @override
  String get cloudHelp4 => '4. Activa tu nube y toca OK.';

  @override
  String get cloudHelp5 =>
      'Dropbox no aparece mientras su app tenga un código.';

  @override
  String proIntro(String devices) {
    String _temp0 = intl.Intl.selectLogic(devices, {
      'android': 'Más formas de leer, en todos tus teléfonos y tablets.',
      'other': 'Más formas de leer, en todos tus iPhone y iPad.',
    });
    return '$_temp0';
  }

  @override
  String proUnlockFor(String price) {
    return 'Desbloquear por $price';
  }

  @override
  String get proUnlocked => 'Desbloqueado';

  @override
  String get proNowUnlocked => 'SpinRack Pro está desbloqueado.';

  @override
  String proStoreAsking(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Consultando el precio en Google Play…',
      'other': 'Consultando el precio en el App Store…',
    });
    return '$_temp0';
  }

  @override
  String proCantReach(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'No se puede contactar con Google Play. ¿Tienes conexión?',
      'other': 'No se puede contactar con el App Store. ¿Tienes conexión?',
    });
    return '$_temp0';
  }

  @override
  String get tryAgain => 'Reintentar';

  @override
  String get proPayOnce => 'Paga una vez. Nunca una suscripción.';

  @override
  String get proWaiting =>
      'Esperando aprobación. Después, Pro se desbloquea solo.';

  @override
  String get proRestore => 'Restaurar compras';

  @override
  String get proNotNow => 'Ahora no';

  @override
  String get proFree =>
      'Siempre gratis: leer, importar cómics, limpiar las páginas y sincronizar tu progreso con Komga, Kavita o LCS.';

  @override
  String get proFuture => 'Una sola compra cubre todas las versiones futuras.';

  @override
  String get proZoom => 'Zoom guiado';

  @override
  String get proZoomLine => 'Todos tus cómics, viñeta por viñeta';

  @override
  String get proZoomLineSpreads =>
      'Páginas dobles por mitades, y viñetas con LCS';

  @override
  String get proZoomPicture =>
      'Zoom guiado: el lector recorre la página viñeta por viñeta.';

  @override
  String proLocks(String unlock) {
    return 'Bloqueo con $unlock';
  }

  @override
  String get proLocksPasscode => 'Bloqueo con código';

  @override
  String get proLocksLine => 'Oculta cualquier serie hasta que la desbloquees';

  @override
  String get proPrivate => 'Lectura privada';

  @override
  String get proPrivateLine => 'Sin historial ni estadísticas';

  @override
  String get proWidgets => 'Widgets';

  @override
  String get proWidgetsLine =>
      'Para la pantalla de inicio y la pantalla bloqueada';

  @override
  String get proDownloads => 'Descargas ilimitadas';

  @override
  String get proDownloadsLine => 'Lleva los cómics de tu servidor sin conexión';

  @override
  String get proStats => 'Tu semana como página de cómic';

  @override
  String get proStatsLine => 'Con rachas, horas e historial';

  @override
  String get proCurl => 'Página que se curva';

  @override
  String get proCurlLine => 'Las páginas se pasan como papel';

  @override
  String get proServers => 'Más de un servidor';

  @override
  String get proServersLine => 'Casa, trabajo, el de un amigo';

  @override
  String get proBuyFailed =>
      'No se pudo iniciar la compra. Prueba con «Restaurar compras».';

  @override
  String proBuyOffline(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'No se pudo contactar con Google Play. Revisa tu conexión e inténtalo de nuevo.',
      'other':
          'No se pudo contactar con el App Store. Revisa tu conexión e inténtalo de nuevo.',
    });
    return '$_temp0';
  }

  @override
  String proRestoreFailed(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'No se pudo consultar Google Play. Inténtalo de nuevo.',
      'other': 'No se pudo consultar el App Store. Inténtalo de nuevo.',
    });
    return '$_temp0';
  }

  @override
  String get proNothingToRestore => 'No hay compras que restaurar.';

  @override
  String whyDownloadsUsed(int count) {
    return 'Ya usaste tus $count descargas gratis. Las descargas son parte de Pro.';
  }

  @override
  String whyDownloadTooMany(int left, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other:
          'Esta descarga tiene $count números y te quedan $left descargas gratis. Obtén Pro para descargarlos todos o descarga los números uno por uno desde la lista.',
      one:
          'Esta descarga tiene $count números y te queda $left descarga gratis. Obtén Pro para descargarlos todos o descarga los números uno por uno desde la lista.',
    );
    return '$_temp0';
  }

  @override
  String get whyDownloadLast =>
      'Esa fue tu última descarga gratis. Con Pro descargas todo lo que quieras.';

  @override
  String downloadsLeft(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'Descargando. Te quedan $left descargas gratis.',
      one: 'Descargando. Te queda $left descarga gratis.',
    );
    return '$_temp0';
  }

  @override
  String get whyZoom => 'El zoom guiado es parte de Pro.';

  @override
  String whyZoomOver(int count) {
    return 'El zoom guiado fue gratis en $count números. Es parte de Pro.';
  }

  @override
  String get whyZoomLast =>
      'Ese fue tu último número gratis con zoom guiado. Con Pro sigue activo en todos tus cómics.';

  @override
  String get whyCurlOver =>
      'La página que se curva fue gratis en un número. Es parte de Pro.';

  @override
  String get whyCurlLast =>
      'Ese fue tu número gratis con la página que se curva. Con Pro la tienes en todos tus cómics.';

  @override
  String whyFinished(int count, String app) {
    return 'Terminaste $count cómics en $app. Esto es lo que agrega Pro.';
  }

  @override
  String get whyServers => 'Ten todos tus servidores en una sola app con Pro.';

  @override
  String get whyWidgets => 'Pon tus propios cómics en los widgets con Pro.';

  @override
  String get whyPrivate =>
      'Lee sin guardar historial ni estadísticas, con Pro.';

  @override
  String whyLocks(String unlock) {
    return 'Oculta series con $unlock y Pro.';
  }

  @override
  String whyLocksOne(String unlock) {
    return 'Oculta esta serie con $unlock y Pro.';
  }

  @override
  String get whyLocksPasscode => 'Oculta series con tu código y Pro.';

  @override
  String get whyLocksOnePasscode => 'Oculta esta serie con tu código y Pro.';

  @override
  String get whyAlreadyPro =>
      'Ya tienes SpinRack Pro. No hay nada que comprar.';

  @override
  String get whyOwned =>
      'Ya compraste SpinRack Pro. Toca «Restaurar compras» para desbloquearlo aquí.';
}
