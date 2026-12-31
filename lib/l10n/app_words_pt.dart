// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_words.dart';

// ignore_for_file: type=lint

/// The translations for Portuguese (`pt`).
class AppWordsPt extends AppWords {
  AppWordsPt([String locale = 'pt']) : super(locale);

  @override
  String get back => 'Voltar';

  @override
  String get close => 'Fechar';

  @override
  String get welcomeTitle => 'Seus quadrinhos, onde quiser';

  @override
  String get welcomeLine =>
      'Conecte o servidor onde eles estão ou abra arquivos que você já tem.';

  @override
  String get welcomeLineServerOnly => 'Conecte o servidor onde eles estão.';

  @override
  String get connectServer => 'Conectar um servidor';

  @override
  String get pickFreeClassic => 'Escolher um clássico grátis';

  @override
  String get importFromFiles => 'Importar quadrinhos do app Arquivos';

  @override
  String get importComics => 'Importar quadrinhos';

  @override
  String get importShort => 'Importar';

  @override
  String get importLooking => 'Procurando quadrinhos';

  @override
  String importPage(int page, int pages) {
    return 'Importando a página $page de $pages';
  }

  @override
  String importDownloading(int number, int total) {
    return 'Baixando $number de $total';
  }

  @override
  String importRunning(int number, int total) {
    return 'Importando $number de $total';
  }

  @override
  String get importPickerFailed =>
      'Não foi possível abrir o seletor de arquivos.';

  @override
  String get backToServer => 'Voltar ao servidor';

  @override
  String get sampleTry => 'Ler um quadrinho de exemplo';

  @override
  String get sampleCredit =>
      'Pepper&Carrot de David Revoy, CC BY 4.0, www.peppercarrot.com';

  @override
  String get sampleFailed =>
      'Não foi possível adicionar o quadrinho de amostra.';

  @override
  String cloudOpen(String cloud) {
    return 'Abrir $cloud';
  }

  @override
  String get cloudOpenAny => 'Abrir uma nuvem';

  @override
  String get cloudInstead => 'Não tem servidor? Leia da sua própria nuvem.';

  @override
  String get serverAdd => 'Adicionar servidor';

  @override
  String get serverEdit => 'Editar servidor';

  @override
  String get serverAddress => 'Endereço';

  @override
  String get serverUsername => 'Nome de usuário';

  @override
  String get serverPassword => 'Senha';

  @override
  String get serverApiKey => 'Chave de API';

  @override
  String get serverOptional => 'Opcional';

  @override
  String get serverProxyHint => 'Para um proxy com login próprio';

  @override
  String get serverUseLogin => 'Usar nome de usuário e senha';

  @override
  String get serverUseKey => 'Usar uma chave de API';

  @override
  String get serverPasswordOnly => 'Usar só uma senha';

  @override
  String get serverUsernameToo => 'Usar também um nome de usuário';

  @override
  String get serverOpdsNote =>
      'Funciona com BookOrbit, Calibre-Web e outros catálogos OPDS. No BookOrbit, entre com um usuário OPDS das configurações dele.';

  @override
  String get serverScan => 'Escanear o código no LCS';

  @override
  String get serverConnect => 'Conectar';

  @override
  String get serverChecking => 'Verificando…';

  @override
  String get serverTryHttp => 'Tentar com http';

  @override
  String get openSettings => 'Abrir Ajustes';

  @override
  String cameraOff(String app) {
    return 'O acesso à câmera está desativado para o $app. Ative em Ajustes ou digite o endereço.';
  }

  @override
  String get cameraMissing =>
      'A câmera não está disponível. Digite o endereço.';

  @override
  String get codeNotServer =>
      'Esse código não é um endereço de servidor. Escaneie o que o LCS mostra.';

  @override
  String get loginWrong => 'Nome de usuário ou senha incorretos';

  @override
  String get passwordWrong => 'Senha incorreta';

  @override
  String get passwordNeeded => 'Este servidor precisa de uma senha';

  @override
  String opdsRefused(String address) {
    return 'O catálogo em $address precisa de um nome de usuário e uma senha válidos. Confira seu login.';
  }

  @override
  String opdsFailed(String address) {
    return 'Não foi possível abrir um catálogo OPDS em $address. Digite o endereço do catálogo OPDS que aparece nas configurações do seu servidor e o seu login, se houver.';
  }

  @override
  String signInFailed(String server, String address) {
    return 'Não foi possível entrar no $server em $address. Confira o endereço e o seu login.';
  }

  @override
  String serverSilent(String address) {
    return 'Não foi possível acessar um servidor em $address. Confira o endereço e se o servidor está ligado.';
  }

  @override
  String get httpHint => 'Muitos servidores domésticos usam http, não https.';

  @override
  String get httpWarning =>
      'Com http, seu login é enviado sem criptografia, então só tente em uma rede em que você confia.';

  @override
  String importFrom(String device) {
    return 'Deste $device, do iCloud Drive, Dropbox, Google Drive ou OneDrive.';
  }

  @override
  String importLeavesPad(String device) {
    return 'Eles ficam neste $device, separados do seu servidor, e a Library passa a mostrá-los. Para voltar, abra Settings e depois Servers.';
  }

  @override
  String importLeavesPhone(String device) {
    return 'Eles ficam neste $device, separados do seu servidor, e a Library passa a mostrá-los. Para voltar, abra More e depois Servers.';
  }

  @override
  String get importChoose => 'Escolher quadrinhos';

  @override
  String get importChooseLine => 'Um ou mais arquivos CBZ, CBR, PDF ou ePUB.';

  @override
  String get importFolder => 'Importar uma pasta inteira';

  @override
  String get importFolderLine =>
      'Copia uma única vez todos os quadrinhos dela e das subpastas. Os que você adicionar depois não vêm junto. O Google Drive e o OneDrive talvez só deixem escolher quadrinhos.';

  @override
  String get cloudHelp => 'Sua nuvem não aparece no app Arquivos?';

  @override
  String get cloudHelp1 => '1. Instale o app dela e entre na sua conta.';

  @override
  String get cloudHelp2 => '2. Abra o app Arquivos e depois Explorar.';

  @override
  String get cloudHelp3 =>
      '3. Toque no botão Mais (três pontos) e depois em Editar.';

  @override
  String get cloudHelp4 => '4. Ative a sua nuvem e toque em OK.';

  @override
  String get cloudHelp5 =>
      'O Dropbox fica oculto enquanto o app dele tiver um código.';

  @override
  String proIntro(String devices) {
    String _temp0 = intl.Intl.selectLogic(devices, {
      'android': 'Mais formas de ler, em todos os seus celulares e tablets.',
      'other': 'Mais formas de ler, em todos os seus iPhones e iPads.',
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
  String get proNowUnlocked => 'O SpinRack Pro está desbloqueado.';

  @override
  String proStoreAsking(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Consultando o preço no Google Play…',
      'other': 'Consultando o preço na App Store…',
    });
    return '$_temp0';
  }

  @override
  String proCantReach(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Não foi possível acessar o Google Play. Você está online?',
      'other': 'Não foi possível acessar a App Store. Você está online?',
    });
    return '$_temp0';
  }

  @override
  String get tryAgain => 'Tentar de novo';

  @override
  String get proPayOnce => 'Pague uma vez. Nunca uma assinatura.';

  @override
  String get proWaiting =>
      'Aguardando aprovação. Depois, o Pro é desbloqueado sozinho.';

  @override
  String get proRestore => 'Restaurar compras';

  @override
  String get proNotNow => 'Agora não';

  @override
  String get proFree =>
      'Sempre grátis: ler, importar quadrinhos, limpar as páginas e sincronizar seu progresso com Komga, Kavita ou LCS.';

  @override
  String get proFuture => 'Uma única compra cobre todas as versões futuras.';

  @override
  String get proZoom => 'Zoom guiado';

  @override
  String get proZoomLine => 'Todos os quadrinhos, quadro a quadro';

  @override
  String get proZoomLineSpreads =>
      'Páginas duplas em metades, e quadros com o LCS';

  @override
  String get proZoomPicture =>
      'Zoom guiado: o leitor percorre a página quadro a quadro.';

  @override
  String proLocks(String unlock) {
    return 'Bloqueio com $unlock';
  }

  @override
  String get proLocksPasscode => 'Bloqueio com código';

  @override
  String get proLocksLine => 'Oculte qualquer série até você desbloqueá-la';

  @override
  String get proPrivate => 'Leitura privada';

  @override
  String get proPrivateLine => 'Sem histórico e sem estatísticas';

  @override
  String get proWidgets => 'Widgets';

  @override
  String get proWidgetsLine => 'Para a Tela de Início e a Tela Bloqueada';

  @override
  String get proDownloads => 'Downloads ilimitados';

  @override
  String get proDownloadsLine => 'Leve os quadrinhos do seu servidor offline';

  @override
  String get proStats => 'Sua semana como página de quadrinho';

  @override
  String get proStatsLine => 'Com sequências de dias, horas e histórico';

  @override
  String get proCurl => 'Página que se curva';

  @override
  String get proCurlLine => 'As páginas viram como papel';

  @override
  String get proServers => 'Mais de um servidor';

  @override
  String get proServersLine => 'Casa, trabalho, o de um amigo';

  @override
  String get proBuyFailed =>
      'Não foi possível iniciar a compra. Tente “Restaurar compras”.';

  @override
  String proBuyOffline(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play':
          'Não foi possível acessar o Google Play. Confira sua conexão e tente de novo.',
      'other':
          'Não foi possível acessar a App Store. Confira sua conexão e tente de novo.',
    });
    return '$_temp0';
  }

  @override
  String proRestoreFailed(String store) {
    String _temp0 = intl.Intl.selectLogic(store, {
      'play': 'Não foi possível consultar o Google Play. Tente de novo.',
      'other': 'Não foi possível consultar a App Store. Tente de novo.',
    });
    return '$_temp0';
  }

  @override
  String get proNothingToRestore => 'Nenhuma compra para restaurar.';

  @override
  String whyDownloadsUsed(int count) {
    return 'Você já usou seus $count downloads grátis. Os downloads fazem parte do Pro.';
  }

  @override
  String whyDownloadTooMany(int left, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other:
          'Este download tem $count edições, e você ainda tem $left downloads grátis. Adquira o Pro para baixar todas ou baixe as edições uma a uma pela lista.',
      one:
          'Este download tem $count edições, e você ainda tem $left download grátis. Adquira o Pro para baixar todas ou baixe as edições uma a uma pela lista.',
    );
    return '$_temp0';
  }

  @override
  String get whyDownloadLast =>
      'Esse foi seu último download grátis. Com o Pro, você baixa quantos quiser.';

  @override
  String downloadsLeft(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: 'Baixando. Restam $left downloads grátis.',
      one: 'Baixando. Resta $left download grátis.',
    );
    return '$_temp0';
  }

  @override
  String get whyZoom => 'O zoom guiado faz parte do Pro.';

  @override
  String whyZoomOver(int count) {
    return 'O zoom guiado foi grátis em $count edições. Ele faz parte do Pro.';
  }

  @override
  String get whyZoomLast =>
      'Essa foi sua última edição grátis com zoom guiado. Com o Pro, ele continua ativo em todos os quadrinhos.';

  @override
  String get whyCurlOver =>
      'A página que se curva foi grátis em uma edição. Ela faz parte do Pro.';

  @override
  String get whyCurlLast =>
      'Essa foi sua edição grátis com a página que se curva. Com o Pro, ela fica em todos os quadrinhos.';

  @override
  String whyFinished(int count, String app) {
    return 'Você terminou $count quadrinhos no $app. Veja o que o Pro acrescenta.';
  }

  @override
  String get whyServers =>
      'Tenha todos os seus servidores em um só app com o Pro.';

  @override
  String get whyWidgets =>
      'Coloque seus próprios quadrinhos nos widgets com o Pro.';

  @override
  String get whyPrivate =>
      'Leia sem salvar histórico nem estatísticas, com o Pro.';

  @override
  String whyLocks(String unlock) {
    return 'Oculte séries com $unlock e o Pro.';
  }

  @override
  String whyLocksOne(String unlock) {
    return 'Oculte esta série com $unlock e o Pro.';
  }

  @override
  String get whyLocksPasscode => 'Oculte séries com o seu código e o Pro.';

  @override
  String get whyLocksOnePasscode =>
      'Oculte esta série com o seu código e o Pro.';

  @override
  String get whyAlreadyPro =>
      'Você já tem o SpinRack Pro. Não há nada para comprar.';

  @override
  String get whyOwned =>
      'Você já comprou o SpinRack Pro. Toque em “Restaurar compras” para desbloqueá-lo aqui.';
}
