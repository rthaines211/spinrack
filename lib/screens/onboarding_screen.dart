import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../config/app_theme.dart';
import '../config/flavor.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../providers/accent_provider.dart';
import '../providers/mac_server_provider.dart' show macServerUsername;
import '../providers/providers.dart';
import '../providers/server_actions.dart' show sameServer;
import '../providers/source_provider.dart';
import '../models/server_source.dart';
import '../providers/new_look_provider.dart';
import '../widgets/cloud_button.dart';
import '../widgets/local_import_button.dart';
import '../widgets/look_setup.dart';
import '../services/kavita_client.dart';
import '../services/server_code_scanner.dart';
import '../services/server_finder.dart';
import '../widgets/spinrack_mark.dart';
import '../config/server_url.dart';

export '../config/server_url.dart';

/// First launch with no server (every store install): ask for the server
/// type, URL and (Komga/Kavita) login, check it answers, then save it as the default
/// source. `app.dart` swaps to the shell once the active source has a URL, so
/// this never pushes.
///
/// With [onConnected] it is the Servers screen's edit/add form instead: it
/// gets an app bar, starts from [initial], and hands the probed server to
/// [onConnected] rather than saving it.
///
/// In look D, adding a server starts with only its address: [findServer] works
/// out the kind, and "Pick the kind yourself" brings the tabs.
class OnboardingScreen extends ConsumerStatefulWidget {
  /// HTTP status from a candidate source (normalized URL, type, credentials),
  /// null when unreachable. Defaults to the source's client `probeStatus`.
  final Future<int?> Function(ServerSource candidate)? probe;

  /// Kavita's auth key for the candidate's username and password, null when
  /// refused. Defaults to [KavitaClient.login].
  final Future<String?> Function(ServerSource candidate)? kavitaLogin;

  /// What is at a typed address. Defaults to [findServer].
  final FindServer? find;

  /// The server being edited: prefills type, address and login.
  final ServerSource? initial;

  /// Edit/add mode: called with the server once it answers.
  final Future<void> Function(ServerSource found)? onConnected;

  const OnboardingScreen(
      {super.key,
      this.probe,
      this.kavitaLogin,
      this.find,
      this.initial,
      this.onConnected});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

/// How the kind of server is settled: worked out from the address, known
/// (found, or scanned), or picked on the tabs.
enum _Kind { find, known, manual }

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _urlCtrl = TextEditingController();
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();
  late final _fields = Listenable.merge([_urlCtrl, _userCtrl, _passCtrl, _keyCtrl]);
  var _type = SourceType.komga;
  var _kind = _Kind.find;
  // What was found, and what to know before signing in to it.
  String? _foundNote;
  bool _useKey = false;
  bool _probing = false;
  String? _error;
  // Gutter server only: set once a candidate answered 401, so the server
  // needs a password.
  String? _authUrl;
  // Gutter server only: the Username field is out. LCS takes any name, so it
  // stays away unless asked for: a proxy in front of LCS can have its own login.
  bool _askUser = false;
  // The address came from a scanned code and hasn't been edited since.
  bool _scanned = false;
  // The same address over plain http, to offer under the error: https got no
  // answer, and only the person may send a login unencrypted.
  String? _httpUrl;
  // Camera access is off: offer Settings under the error.
  bool _cameraOff = false;
  // When the last try failed with no answer at all, and whether the app left
  // the foreground around then (see [_onLifecycle]).
  DateTime? _failedAt;
  bool _interrupted = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    final s = widget.initial;
    if (s == null) return;
    _type = s.type == SourceType.komga ||
            s.type == SourceType.kavita ||
            s.type == SourceType.opds
        ? s.type
        : SourceType.custom;
    _urlCtrl.text = s.address;
    _userCtrl.text = s.username ?? '';
    _passCtrl.text = s.password ?? '';
    _keyCtrl.text = s.apiKey ?? '';
    _useKey = _komga && s.authType == AuthType.apiKey;
    if (!_komga && s.authType == AuthType.basic) _authUrl = s.baseUrl;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    for (final c in [_urlCtrl, _userCtrl, _passCtrl, _keyCtrl]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Komga or Kavita: a login form up front (vs the Gutter server's prompt
  /// on a 401).
  bool get _komga => _type != SourceType.custom;

  /// OPDS: the login is optional (many catalogs are open, Kavita's has its
  /// key in the address) and there is no API-key option.
  bool get _opds => _type == SourceType.opds;

  /// Only an address so far. Editing a server and the old look have the tabs.
  bool get _finding =>
      _kind == _Kind.find &&
      widget.initial == null &&
      ref.read(newLookProvider);

  bool get _canConnect =>
      !_probing &&
      _urlCtrl.text.trim().isNotEmpty &&
      (_finding ||
          !_komga ||
          _opds ||
          (_useKey
              ? _keyCtrl.text.trim().isNotEmpty
              : _userCtrl.text.trim().isNotEmpty && _passCtrl.text.isNotEmpty));

  /// The Basic username for a Gutter server: the one typed, else the one the
  /// server being edited already has, else any name (LCS ignores it).
  String get _gutterUser {
    final saved = widget.initial;
    final name = _askUser
        ? _userCtrl.text.trim()
        : saved?.type == SourceType.custom
            ? saved?.username ?? ''
            : '';
    return name.isEmpty ? macServerUsername : name;
  }

  ServerSource _noLogin(String url) => ServerSource(
        id: 'default',
        name: 'My Server',
        type: _type,
        baseUrl: url,
        authType: AuthType.none,
        isDefault: true,
      );

  ServerSource _candidate(String url) {
    if (!_komga && _authUrl == null) {
      // A code can hold anyone's address: never send it a saved login.
      if (_scanned) return _noLogin(url);
      // First try on a Gutter server: whatever auth the server being edited
      // (or the default source) already has, e.g. the personal build's
      // built-in key, so a server that accepts it connects unprompted. Another
      // server's login never goes to an address being added.
      final ServerSource current =
          widget.initial ?? ref.read(activeSourceProvider);
      final its = widget.initial != null
          ? current.type == _type
          : current.baseUrl.isEmpty ||
              sameServer(current, current.copyWith(baseUrl: url)) &&
                  current.type == _type;
      if (!its) return _noLogin(url);
      return ServerSource(
        id: 'default',
        name: 'My Server',
        type: _type,
        baseUrl: url,
        authType: current.authType,
        username: current.username,
        password: current.password,
        apiKey: current.apiKey,
        isDefault: true,
      );
    }
    if (_opds) {
      // The origin is the source's address, so feed paths concatenate onto
      // it and the login goes to that origin only (OpdsClient).
      final u = Uri.parse(url);
      final user = _userCtrl.text.trim();
      return ServerSource(
        id: 'default',
        name: _type.label,
        type: _type,
        baseUrl: u.origin,
        catalogPath: '${u.path}${u.hasQuery ? '?${u.query}' : ''}',
        authType: user.isEmpty ? AuthType.none : AuthType.basic,
        username: user.isEmpty ? null : user,
        password: user.isEmpty ? null : _passCtrl.text,
        isDefault: true,
      );
    }
    final basic = !_komga || !_useKey;
    return ServerSource(
      id: 'default',
      name: _komga ? _type.label : 'My Server',
      type: _type,
      baseUrl: url,
      authType: basic ? AuthType.basic : AuthType.apiKey,
      username: !basic
          ? null
          : _komga
              ? _userCtrl.text.trim()
              : _gutterUser,
      password: basic ? _passCtrl.text : null,
      apiKey: basic ? null : _keyCtrl.text.trim(),
      isDefault: true,
    );
  }

  Future<String?> _defaultKavitaLogin(ServerSource s) => KavitaClient(
          baseUrl: s.baseUrl, deviceId: ref.read(serverConfigProvider).deviceId)
      .login(s.username ?? '', s.password ?? '');

  /// Kavita has no basic auth: trade the login for the account's auth key,
  /// which is what gets saved.
  Future<ServerSource?> _withKavitaKey(ServerSource s) async {
    if (s.type != SourceType.kavita || s.authType != AuthType.basic) return s;
    final key = await (widget.kavitaLogin ?? _defaultKavitaLogin)(s);
    if (key == null) return null;
    return ServerSource(
      id: s.id,
      name: s.name,
      type: s.type,
      baseUrl: s.baseUrl,
      authType: AuthType.apiKey,
      apiKey: key,
      isDefault: s.isDefault,
    );
  }

  Future<int?> _defaultProbe(ServerSource source) =>
      clientFor(source, deviceId: ref.read(serverConfigProvider).deviceId)
          .probeStatus();

  bool _ok(int? s) => s != null && s >= 200 && s < 300;

  /// Scans the QR code LCS shows, fills in its address and connects: with the
  /// code's own password when it carries one, else asking for it when the
  /// server wants one.
  Future<void> _scan() async {
    String? text;
    String? problem;
    var off = false;
    try {
      text = await ref.read(serverCodeScannerProvider)();
      if (text == null) return; // cancelled
    } on PlatformException catch (e) {
      off = e.code == 'denied';
      problem = off
          ? 'Camera access is off for $appName. Turn it on in Settings, or '
              'type the address.'
          : "The camera isn't available. Type the address instead.";
    } on MissingPluginException {
      problem = "The camera isn't available. Type the address instead.";
    }
    if (!mounted) return;
    final server = text == null ? null : scannedServer(text);
    if (server == null) {
      setState(() {
        _error = problem ??
            "That code isn't a server address. Scan the one LCS shows.";
        _cameraOff = off;
      });
      return;
    }
    _urlCtrl.text = server.url;
    _type = SourceType.custom;
    if (_finding) _kind = _Kind.known;
    _scanned = true;
    _authUrl = null;
    if (server.password case final password?) {
      _passCtrl.text = password;
      _authUrl = server.url;
    }
    await _connect();
  }

  /// iOS asks about the local network at the first try at an address at home,
  /// and that try fails before anyone can answer. The question takes the app
  /// out of the foreground: once it's back, the same address is tried again,
  /// once, without being asked.
  // ponytail: any other interruption looks the same and costs one more try.
  void _onLifecycle(AppLifecycleState state) {
    if (isMac || isAndroid) return;
    if (state != AppLifecycleState.resumed) {
      final failed = _failedAt;
      if (_probing ||
          failed != null &&
              DateTime.now().difference(failed) < const Duration(seconds: 2)) {
        _interrupted = true;
      }
    } else if (_interrupted && !_probing) {
      _interrupted = false;
      if (_failedAt != null && _canConnect) _connect(again: true);
    }
  }

  /// Works out what is at the address. What needs no login is connected to
  /// right away; for the rest the login fields come out.
  Future<void> _find({required bool again}) async {
    // A login typed for another address must not go along to this one.
    for (final c in [_userCtrl, _passCtrl, _keyCtrl]) {
      c.clear();
    }
    _useKey = false;
    final typed = _urlCtrl.text;
    if (isOpdsAddress(typed)) {
      _type = SourceType.opds;
      _kind = _Kind.known;
      return _connect(again: again);
    }
    setState(() {
      _probing = true;
      _failedAt = null;
      _error = null;
      _cameraOff = false;
    });
    final found = await (widget.find ?? findServer)(typed);
    if (!mounted) return;
    // Picked by hand, or typed on, while this was looking.
    if (!_finding || _urlCtrl.text != typed) {
      setState(() => _probing = false);
      return;
    }
    if (!found.answered && !again) {
      if (_backAlready()) return _find(again: true);
      _failedAt = DateTime.now();
    } else {
      _interrupted = false;
    }
    final type = found.type;
    if (type == null) {
      setState(() {
        _probing = false;
        if (found.answered) _kind = _Kind.manual;
        _error = found.answered
            ? "Something answered at ${found.url}, but $appName can't tell "
                'what it is. Pick the kind of server.'
            : "Couldn't reach a server at ${found.url}. "
                'Check the address and that the server is running.';
      });
      return;
    }
    final asks = type == SourceType.opds
        ? found.needsLogin
        : type != SourceType.custom;
    final name = type == SourceType.opds ? 'an OPDS catalog' : type.label;
    final unasked = found.url.startsWith('http://') && !typed.contains('://');
    setState(() {
      _probing = false;
      _urlCtrl.text = found.url;
      _type = type;
      _kind = _Kind.known;
      _foundNote = !asks
          ? null
          : unasked
              ? 'Found $name, over http only. Your login is sent unencrypted, '
                  'so only sign in on a network you trust.'
              : 'Found $name. Sign in to connect.';
    });
    if (!asks) await _connect();
  }

  /// Interrupted and already back: the answer came while this was trying.
  bool _backAlready() {
    if (!_interrupted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return false;
    }
    _interrupted = false;
    return true;
  }

  /// Tries the address as typed. [again]: the one retry of [_onLifecycle].
  Future<void> _connect({bool again = false}) async {
    if (_finding) return _find(again: again);
    // A login is never retried over plain http unless typed: a blocked 443
    // would otherwise send the password in the clear.
    var candidates = _authUrl != null
        ? [_authUrl!]
        : serverUrlCandidates(_urlCtrl.text).take(_komga ? 1 : 2).toList();
    // Just a server address: look for its catalog where BookOrbit,
    // Calibre-Web and Komga keep it.
    if (_opds) candidates = [for (final c in candidates) ...opdsCatalogCandidates(c)];
    final withAuth = _authUrl != null;
    setState(() {
      _probing = true;
      _failedAt = null;
      _error = null;
      _httpUrl = null;
      _cameraOff = false;
    });
    ServerSource? found;
    String? needsAuth;
    // OPDS: a catalog that answered but refused the login.
    String? loginRefused;
    // Something answered over https, so http isn't what's wrong.
    var answered = false;
    for (final c in candidates) {
      final source = await _withKavitaKey(_candidate(c));
      if (source == null) continue;
      final status = await (widget.probe ?? _defaultProbe)(source);
      if (status != null) answered = true;
      if (_ok(status)) {
        found = source;
        break;
      }
      if (!_komga && status == 401) {
        needsAuth = c;
        break;
      }
      if (_opds && (status == 401 || status == 403)) loginRefused ??= c;
    }
    if (!mounted) return;
    if (found == null && !answered && !again) {
      if (_backAlready()) return _connect(again: true);
      _failedAt = DateTime.now();
    } else {
      _interrupted = false;
    }
    // The login worked, so a password app may offer to save it.
    if (found != null && (!_komga || !_useKey)) {
      TextInput.finishAutofillContext();
    }
    if (found != null && widget.onConnected != null) {
      await widget.onConnected!(found);
      if (mounted) setState(() => _probing = false);
    } else if (found != null) {
      // Both, as Settings → Server URL does: covers and series detail build
      // URLs from ServerConfig, the API client from the source.
      await ref.read(serverConfigProvider).setServerUrl(found.baseUrl);
      if (!mounted) return;
      ref.read(sourceListProvider.notifier).setDefaultServer(found);
    } else if (needsAuth != null) {
      setState(() {
        _probing = false;
        _authUrl = needsAuth;
        _error = withAuth
            ? (_askUser ? 'Wrong username or password' : 'Wrong password')
            : 'This server needs a password';
      });
    } else {
      // With a login, http is never tried unasked (see above): say so, since
      // most servers at home have no https.
      final http = _komga && !answered && !_urlCtrl.text.contains('://')
          ? serverUrlCandidates(_urlCtrl.text).last
          : null;
      setState(() {
        _probing = false;
        _httpUrl = http;
        _error = _opds && loginRefused != null
            ? 'The catalog at $loginRefused needs a username and password '
                'it accepts. Check your login.'
            : _opds
            ? "Couldn't open an OPDS catalog at ${candidates.first}. Enter "
                "the OPDS catalog address from your server's settings, and "
                'your login if it has one.'
            : _komga
            ? "Couldn't sign in to ${_type.label} at ${candidates.first}. "
                'Check the address and your login.'
            : "Couldn't reach a server at ${candidates.first}. "
                'Check the address and that the server is running.';
        if (http != null) {
          _error = '$_error Many servers at home use http, not https.'
              '${_sendsLogin ? ' Over http your login is sent '
                  'unencrypted, so only try it on a network you trust.' : ''}';
        }
      });
    }
  }

  bool get _sendsLogin => !_opds || _userCtrl.text.trim().isNotEmpty;

  /// [_httpUrl], picked by the person: from here on it's the address typed.
  void _connectHttp() {
    _urlCtrl.text = _httpUrl!;
    _connect();
  }

  Widget _field(TextEditingController c, String label,
          {String? hint,
          bool obscure = false,
          bool autofocus = false,
          TextInputType? keyboard,
          List<String> autofill = const [],
          ValueChanged<String>? onChanged}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: c,
          obscureText: obscure,
          autofocus: autofocus,
          keyboardType: keyboard,
          autofillHints: autofill,
          autocorrect: false,
          enableSuggestions: false,
          onChanged: onChanged,
          onSubmitted: (_) => _canConnect ? _connect() : null,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  void _pickType(SourceType type) => setState(() {
        _failedAt = null;
        _type = type;
        _foundNote = null;
        if (_opds) _useKey = false;
        _error = null;
        _httpUrl = null;
        _cameraOff = false;
        _authUrl = null;
        _scanned = false;
      });

  /// The tabs, on what was found if anything was.
  void _pickYourself() => setState(() {
        _kind = _Kind.manual;
        _foundNote = null;
        _error = null;
        _cameraOff = false;
      });

  /// From look D's welcome: the form, saved as the first launch always did.
  /// `app.dart` then swaps the welcome for the shell underneath, and the form
  /// closes onto it.
  void _openForm() {
    final config = ref.read(serverConfigProvider);
    final sources = ref.read(sourceListProvider.notifier);
    Navigator.of(context).push(MaterialPageRoute<void>(
      settings: const RouteSettings(name: '/onboarding/server'),
      builder: (ctx) => OnboardingScreen(
        probe: widget.probe,
        kavitaLogin: widget.kavitaLogin,
        find: widget.find,
        onConnected: (found) async {
          await config.setServerUrl(found.baseUrl);
          sources.setDefaultServer(found);
          if (ctx.mounted) Navigator.of(ctx).popUntil((r) => r.isFirst);
        },
      ),
    ));
  }

  /// Look D's form: the same fields, drawn as its own.
  Widget _look(BuildContext context) => ListenableBuilder(
        listenable: _fields,
        builder: (context, _) => LookServerForm(
          title: widget.initial != null ? 'Edit server' : 'Add server',
          type: _type,
          onType: _pickType,
          onPickType: widget.initial == null && _kind != _Kind.manual
              ? _pickYourself
              : null,
          note: _finding
              ? 'Works with Komga, Kavita, LCS, and OPDS catalogs like '
                  'BookOrbit and Calibre-Web.'
              : _foundNote ??
                  (_opds
                      ? 'Works with BookOrbit, Calibre-Web and other OPDS '
                          'catalogs. For BookOrbit, sign in with an OPDS user '
                          'from its settings.'
                      : null),
          keyLabel: _finding
              ? null
              : _komga && !_opds
              ? _useKey
                  ? 'Use username and password'
                  : 'Use an API key'
              : !_komga && _authUrl != null
                  ? _userLabel
                  : null,
          onKey: () => setState(
              () => _komga ? _useKey = !_useKey : _askUser = !_askUser),
          onScan: canScanServerCode &&
                  (_finding || _kind != _Kind.known && !_komga)
              ? _scan
              : null,
          onCameraSettings: _cameraOff ? openCameraSettings : null,
          onHttp: _httpUrl != null && _canConnect ? _connectHttp : null,
          error: _error,
          clouds: widget.initial == null,
          busy: _probing,
          onConnect: _canConnect ? _connect : null,
          fields: [
            LookFormField(_urlCtrl, 'Address',
                hint: _finding ? '192.168.1.5:25600' : _urlHint,
                keyboard: TextInputType.url,
                autofill: _urlFill,
                onChanged: _newUrl),
            if (!_finding && _komga && !_useKey || !_komga && _authUrl != null) ...[
              if (_komga || _askUser)
                LookFormField(_userCtrl, 'Username',
                    hint: _opds
                        ? 'Optional'
                        : _komga
                            ? null
                            : _userHint,
                    keyboard: TextInputType.emailAddress,
                    autofill: _userFill),
              LookFormField(_passCtrl, 'Password',
                  hint: _opds ? 'Optional' : null,
                  obscure: true,
                  autofill: _passFill),
            ],
            if (!_finding && _komga && _useKey)
              LookFormField(_keyCtrl, 'API key', obscure: true),
          ],
        ),
      );

  /// What each field is, for a saved login. The address says so too, or iOS
  /// takes it for the username when a password stands right under it (LCS).
  static const _urlFill = [AutofillHints.url];
  static const _userFill = [AutofillHints.username];
  static const _passFill = [AutofillHints.password];

  /// LCS: a username is only for a proxy in front of it.
  static const _userHint = 'For a proxy with its own login';
  String get _userLabel =>
      _askUser ? 'Use only a password' : 'Use a username too';

  String get _urlHint => switch (_type) {
        SourceType.komga => 'komga.example.com:25600',
        SourceType.kavita => 'kavita.example.com:5000',
        SourceType.opds => 'comics.example.com/opds',
        _ => 'comics.example.com',
      };

  /// A new address starts over: drop the credential prompt and error left
  /// from the last one.
  void _newUrl(String _) {
    _scanned = false;
    if (_authUrl == null && _error == null && _kind != _Kind.known) return;
    setState(() {
      if (_kind == _Kind.known) _kind = _Kind.find;
      _foundNote = null;
      _authUrl = null;
      _error = null;
      _httpUrl = null;
      _cameraOff = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(newLookProvider)) {
      // The first launch is a page of its own; its button opens the form.
      return widget.onConnected == null
          ? LookWelcomePage(onConnect: _openForm)
          : _look(context);
    }
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      appBar: widget.onConnected == null
          ? null
          : AppBar(
              backgroundColor: context.scheme.bg,
              title: Text(widget.initial == null ? 'Add server' : 'Edit server'),
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SpinRackMark(size: 72, accent: accent),
                  const SizedBox(height: 20),
                  Text(appName,
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          fontFamily: 'Sora', fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text('Connect to your comic server',
                      style: TextStyle(color: context.scheme.t2)),
                  const SizedBox(height: 28),
                  SegmentedButton<SourceType>(
                    segments: const [
                      ButtonSegment(
                          value: SourceType.komga, label: Text('Komga')),
                      ButtonSegment(
                          value: SourceType.kavita, label: Text('Kavita')),
                      ButtonSegment(
                          value: SourceType.opds, label: Text('OPDS')),
                      ButtonSegment(
                          value: SourceType.custom,
                          label: Text('LCS')),
                    ],
                    selected: {_type},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => _pickType(s.first),
                  ),
                  const SizedBox(height: 20),
                  ListenableBuilder(
                    listenable: _fields,
                    builder: (context, _) => AutofillGroup(
                      onDisposeAction: AutofillContextAction.cancel,
                      child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!_komga && canScanServerCode) ...[
                          OutlinedButton.icon(
                            icon: Icon(Icons.qr_code_scanner, color: accent),
                            label: Text('Scan the code in LCS',
                                style: TextStyle(color: accent)),
                            onPressed: _probing ? null : _scan,
                          ),
                          const SizedBox(height: 12),
                        ],
                        _field(_urlCtrl, 'Server address',
                            hint: _urlHint,
                            keyboard: TextInputType.url,
                            autofill: _urlFill,
                            onChanged: _newUrl),
                        if (_komga && !_useKey) ...[
                          _field(_userCtrl, 'Username',
                              hint: _opds ? 'Optional' : null,
                              keyboard: TextInputType.emailAddress,
                              autofill: _userFill),
                          _field(_passCtrl, 'Password',
                              hint: _opds ? 'Optional' : null,
                              obscure: true,
                              autofill: _passFill),
                        ],
                        if (!_komga && _authUrl != null) ...[
                          if (_askUser)
                            _field(_userCtrl, 'Username',
                                hint: _userHint, autofill: _userFill),
                          _field(_passCtrl, 'Password',
                              obscure: true,
                              autofill: _passFill,
                              autofocus: widget.initial == null),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () =>
                                  setState(() => _askUser = !_askUser),
                              child: Text(_userLabel),
                            ),
                          ),
                        ],
                        if (_komga && _useKey)
                          _field(_keyCtrl, 'API key', obscure: true),
                        if (_opds)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                                'Works with BookOrbit, Calibre-Web and other '
                                'OPDS catalogs. For BookOrbit, sign in with an '
                                'OPDS user from its settings.',
                                style: TextStyle(
                                    color: context.scheme.t2, fontSize: 13)),
                          ),
                        if (_komga && !_opds)
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                              onPressed: () =>
                                  setState(() => _useKey = !_useKey),
                              child: Text(_useKey
                                  ? 'Use username and password'
                                  : 'Use an API key'),
                            ),
                          ),
                        const SizedBox(height: 4),
                        FilledButton(
                          style:
                              FilledButton.styleFrom(backgroundColor: accent),
                          onPressed: _canConnect ? _connect : null,
                          child: _probing
                              ? const SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : const Text('Connect'),
                        ),
                      ],
                    )),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Text(_error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: context.scheme.t2)),
                    if (_cameraOff)
                      const TextButton(
                          onPressed: openCameraSettings,
                          child: Text('Open Settings')),
                    if (_httpUrl != null)
                      ListenableBuilder(
                        listenable: _fields,
                        builder: (context, _) => TextButton(
                            onPressed: _canConnect ? _connectHttp : null,
                            child: const Text('Try http')),
                      ),
                  ],
                  if (widget.initial == null) ...[
                    const SizedBox(height: 12),
                    const CloudButton(),
                  ],
                  // No server needed. iOS only in v1 (no Android picker).
                  if (widget.onConnected == null && !isAndroid && !isMac) ...[
                    const SizedBox(height: 12),
                    const LocalImportButton(intoLocal: true),
                    const SizedBox(height: 8),
                    const SampleComicButton(),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
