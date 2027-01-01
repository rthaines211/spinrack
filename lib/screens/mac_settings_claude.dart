part of 'mac_settings_screen.dart';

// Settings → Claude. The server Claude reads from is called the comic server
// here, in the dialog, and in what LCS says inside Claude (gutter-server's
// mcpserver/client.go): use the same words in all three.

/// What connecting means, said before anyone does it.
const claudeSees =
    "Claude sees your series, issues and reading history. They're sent to "
    'Anthropic when you ask Claude about them.';

/// To ask Claude first. Each is answered from what LCS gives Claude.
const claudeQuestions = [
  'What should I read next this weekend?',
  'How was my comic year?',
  'Which series did I start and not finish?',
  "Which comics do I have that I haven't read, by a writer I like?",
];

/// To ask once Claude may see pages.
const claudePageQuestion = "What's happening on the page I have open?";

/// Said beside the switch, before anyone turns it on.
const claudePages = 'When you ask about a page, a picture of it is sent to '
    'Anthropic, the company that makes Claude. Nothing is sent until you ask. '
    "Claude can't look past the page you're on unless you say so.";

/// Read again each time the section opens, on coming back from another app
/// (Claude, say), for when Claude last used it, and when this Mac's server
/// starts: its address can be new.
final _readingServerProvider = FutureProvider.autoDispose((ref) {
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  ref.watch(macServerProvider.select((s) => s?.isUp));
  return ref.watch(macServerClientProvider).readingServer();
}, retry: (_, _) => null);

/// Whether that server answers now, and when it was asked: when the section
/// opens, on coming back from another app, and by Try Again.
final _reachProvider = FutureProvider.autoDispose
    .family<({bool on, DateTime at}), ({String url, bool own})>(
        (ref, server) async {
  final back = AppLifecycleListener(onResume: ref.invalidateSelf);
  ref.onDispose(back.dispose);
  final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
  if (server.own && !up) return (on: false, at: clock.now());
  final client = ref.read(readingHttpProvider)();
  ref.onDispose(client.close);
  final on = await comicServerAnswers(client, server.url);
  return (on: on, at: clock.now());
}, retry: (_, _) => null);

/// Makes the client for one check of a comic server. Tests override it.
final readingHttpProvider =
    Provider<http.Client Function()>((_) => http.Client.new);

/// What the Test button says of the answer Claude would get (reading_overview's).
String claudeAnswer(String json) {
  String n(int count, String one, [String? more]) =>
      '$count ${count == 1 ? one : more ?? '${one}s'}';
  try {
    final answer = jsonDecode(json) as Map;
    final totals = answer['totals'] as Map;
    final issues = totals['issues'] as int;
    if (issues == 0) {
      return 'It works, but the comic server has no comics yet. Add a folder '
          'there first.';
    }
    final last = (answer['recent_sessions'] as List?)?.firstOrNull as Map?;
    final name = [last?['series'], last?['issue']].nonNulls.join(', ');
    return 'It works. Claude can see ${n(issues, 'comic')} in '
        '${n(totals['series'] as int, 'series', 'series')}, '
        '${totals['issues_finished']} finished.'
        '${name.isEmpty ? '' : ' You last read $name.'}';
  } catch (e) {
    debugPrint('claude test: $e');
    return claudeSilent;
  }
}

/// When the helper said nothing that makes sense.
const claudeSilent = "LCS's helper for Claude didn't answer. Quit LCS, open it "
    'again, then press Test.';

class _ClaudeRows extends ConsumerStatefulWidget {
  const _ClaudeRows();

  @override
  ConsumerState<_ClaudeRows> createState() => _ClaudeRowsState();
}

class _ClaudeRowsState extends ConsumerState<_ClaudeRows> {
  /// Use This Mac is checking.
  bool _busy = false;

  /// Test is asking, and what came of the last one.
  bool _testing = false;
  String? _tested;

  /// The same question, the same way, as Claude asks.
  Future<void> _test() async {
    setState(() {
      _testing = true;
      _tested = null;
    });
    ({bool ok, String text})? got;
    try {
      got = await ref.read(macServerClientProvider).tryClaude();
    } catch (e) {
      debugPrint('mac settings: $e');
    }
    if (!mounted) return;
    setState(() {
      _testing = false;
      _tested = switch (got) {
        null => claudeSilent,
        (ok: true, text: _)
            when ref.read(_readingServerProvider).value?.moved ?? false =>
          "LCS can answer, but Claude can't find it: LCS was moved. Press "
              'Connect Again…, then Install in Claude.',
        (ok: true, :final text) => claudeAnswer(text),
        (ok: false, :final text) => text,
      };
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// This Mac's own server: LCS knows its address and password already.
  Future<void> _useThisMac() async {
    final s = ref.read(macServerProvider);
    if (s == null || _busy) return;
    setState(() => _busy = true);
    final client = ref.read(readingHttpProvider)();
    final result = await checkReadingServer(client, s.localUrl, s.password);
    client.close();
    if (!mounted) return;
    if (result.issuesRead case final read?) {
      await MacSettingsScreen._run(
          context,
          () => ref
              .read(macServerClientProvider)
              .setReadingServer(s.localUrl, s.password, read, own: true),
          failed: "Couldn't save it. Try again.");
    } else {
      _say("This Mac's server didn't answer. Wait a moment, then try again.");
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ref.invalidate(_readingServerProvider);
  }

  Future<void> _change(Future<void> Function() change, String failed) async {
    setState(() => _tested = null);
    await MacSettingsScreen._run(context, change, failed: failed);
    if (mounted) ref.invalidate(_readingServerProvider);
  }

  Future<void> _connect() async {
    final mac = ref.read(macServerClientProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await mac.connectClaude();
    } catch (e) {
      debugPrint('mac settings: $e');
      final code = e is PlatformException ? e.code : null;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(code == 'noClaude'
            ? SnackBar(
                content: const Text("Claude isn't installed on this Mac."),
                // Not kept until pressed: it would hold back later messages.
                persist: false,
                duration: const Duration(seconds: 10),
                action: SnackBarAction(
                    label: 'Get Claude',
                    onPressed: () =>
                        mac.openUrl('https://claude.ai/download')),
              )
            : SnackBar(
                content: Text(
                    (code == 'moveLCS' ? (e as PlatformException).message : null) ??
                        "Couldn't connect Claude. Try again.")));
    }
    if (mounted) ref.invalidate(_readingServerProvider);
  }

  void _edit(String url) => showShopDialog<void>(context,
      overWindow: true, builder: (_) => _ComicServerDialog(initial: url));

  /// How the chosen server is.
  String _state(MacReadingServer server, ({bool on, DateTime at})? reach) {
    if (!server.passwordReadable) {
      return "LCS can't read the saved password. Choose the server again.";
    }
    final read = server.issuesRead ?? 0;
    return switch (reach) {
      null => 'Checking whether it answers…',
      (on: true, at: _) => "It's on. You had finished $read "
          '${read == 1 ? 'issue' : 'issues'} when you chose it.',
      (on: false, :final at) => "Can't reach it. Last tried ${_when(context, at)}. "
          '${server.own ? 'Start the server on the Server page.' : "Check that it's on, and that this Mac is on the same network."}',
    };
  }

  @override
  Widget build(BuildContext context) {
    final mac = ref.read(macServerClientProvider);
    final state = ref.watch(_readingServerProvider);
    final server = state.hasError ? null : state.value;
    final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
    final url = server?.url;
    final ready = url != null && server!.passwordReadable;
    final asked = _reachProvider((url: url ?? '', own: server?.own ?? false));
    final reach = ready ? ref.watch(asked).value : null;
    final connected = server?.connectedAt, used = server?.lastUsed;
    // Until Claude asks LCS something, its window with Install may be waiting.
    final installing = connected != null &&
        !server!.moved &&
        (used == null || used.isBefore(connected));

    final useThisMac = ShopButton(_busy ? 'Checking…' : 'Use This Mac',
        primary: url == null, onPressed: up && !_busy ? _useThisMac : null);
    const startFirst = 'To use this Mac, start its server on the Server page '
        'first.';
    final why = url == null ? 'Choose the comic server first.' : null;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _Row(
        label: 'Comic server',
        sub: state.hasError
            ? "LCS couldn't read which one is saved."
            : server == null
                ? 'Loading…'
                : url == null
                    ? [
                        'The one Claude reads from: this Mac, or another one '
                            'your iPad or iPhone uses. $claudeSees',
                        if (!up) startFirst,
                      ].join('\n')
                    : [
                        if (!server.own) url,
                        _state(server, reach),
                        if (!server.own && !up) startFirst,
                      ].join('\n'),
        trailing: [
          if (server != null && url == null) ...[
            useThisMac,
            ShopButton('Another Server…', onPressed: () => _edit('')),
          ] else if (server != null || state.hasError) ...[
            if (server?.own ?? false) const _Value('This Mac'),
            if (reach?.on == false)
              ShopButton('Try Again',
                  onPressed: () => ref.invalidate(asked)),
            ShopButton('Change…',
                onPressed: () => _edit(server?.own ?? true ? '' : url ?? '')),
            if (!(server?.own ?? false) || !ready) useThisMac,
            if (url != null)
              ShopButton('Remove',
                  onPressed: () => _change(mac.removeReadingServer,
                      "Couldn't remove the comic server. Try again.")),
          ],
        ],
      ),
      _Row(
        label: 'Connect Claude',
        // LCS can't tell whether Claude installed it, so it never says so.
        sub: [
          if (why != null)
            why
          else if (server != null && !ready)
            "First choose the comic server again: LCS can't read its password."
          else if (server?.moved ?? false)
            "LCS isn't where it was when you connected Claude, so Claude can't "
                'find it. Connect again, and press Install in Claude.'
          else if (server?.outdated ?? false)
            'LCS has something newer for Claude. Press Update, then Install in '
                "Claude. Your choices here stay."
          else if (installing)
            'Claude has opened. Press Install in its window. Nothing there? '
                'Press Connect… again.'
          else if (used == null)
            'Opens the Claude app, which asks before it installs.',
          if (used != null) 'Claude last used this ${_when(context, used)}.',
        ].join('\n'),
        trailing: [
          ShopButton(
              switch (server) {
                MacReadingServer(moved: true) => 'Connect Again…',
                MacReadingServer(outdated: true) => 'Update…',
                _ => 'Connect…',
              },
              primary: ready &&
                  (connected == null && used == null ||
                      server.moved ||
                      server.outdated),
              onPressed: ready ? _connect : null),
        ],
      ),
      _Row(
        label: 'Test',
        live: true,
        sub: why ??
            (_testing
                ? 'Asking what Claude would ask…'
                : _tested ??
                    'Asks LCS the way Claude does, and shows what it gets.'),
        trailing: [
          ShopButton(_testing ? 'Testing…' : 'Test',
              onPressed: url == null || _testing ? null : _test),
        ],
      ),
      if (ready && (connected != null || used != null))
        _Row(label: 'Ask Claude', trailing: [
          for (final q in [
            ...claudeQuestions,
            if (server!.pagesAllowed) claudePageQuestion,
          ])
            _Question(q, onCopy: () {
              Clipboard.setData(ClipboardData(text: q));
              _say('Copied. Paste it in Claude.');
            }),
        ]),
      _Row(
        label: 'Pages',
        sub: why ?? claudePages,
        trailing: [
          _Check(
            label: 'Let Claude see comic pages',
            value: server?.pagesAllowed ?? false,
            onChanged: url == null
                ? null
                : (on) => _change(() => mac.setPagesAllowed(on),
                    "Couldn't change that. Try again."),
          ),
        ],
      ),
      _Row(
        label: 'Queues',
        sub: why ?? 'Claude asks you first, one series at a time.',
        trailing: [
          _Check(
            label: 'Let Claude add to your queues',
            value: server?.queuesAllowed ?? false,
            onChanged: url == null
                ? null
                : (on) => _change(() => mac.setQueuesAllowed(on),
                    "Couldn't change that. Try again."),
          ),
        ],
      ),
      _Row(
        label: 'Matches',
        sub: why ??
            'Claude asks you first. Saving can also change your comic files.',
        trailing: [
          _Check(
            label: 'Let Claude save matches',
            value: server?.matchesAllowed ?? false,
            onChanged: url == null
                ? null
                : (on) => _change(() => mac.setMatchesAllowed(on),
                    "Couldn't change that. Try again."),
          ),
        ],
      ),
    ]);
  }
}

/// A question to ask Claude, with its Copy button.
class _Question extends ConsumerWidget {
  final String text;
  final VoidCallback onCopy;
  const _Question(this.text, {required this.onCopy});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Row(children: [
        Expanded(
          child: Text('“$text”',
              style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: ShopColors.watch(ref, context).tx)),
        ),
        const SizedBox(width: 10),
        Semantics(
          label: 'Copy “$text”',
          button: true,
          excludeSemantics: true,
          onTap: onCopy,
          child: ShopButton('Copy', onPressed: onCopy),
        ),
      ]);
}

/// Asks for the comic server's address and password, and saves them only once
/// that server took them. Closing it, or Cancel, ends a running check.
class _ComicServerDialog extends ConsumerStatefulWidget {
  final String initial;
  const _ComicServerDialog({required this.initial});

  @override
  ConsumerState<_ComicServerDialog> createState() =>
      _ComicServerDialogState();
}

class _ComicServerDialogState extends ConsumerState<_ComicServerDialog> {
  late final _url = TextEditingController(text: widget.initial);
  final _password = TextEditingController();
  final _urlFocus = FocusNode(), _passwordFocus = FocusNode();
  String? _error;

  /// The running check's; null when none is. An answer for another is ignored.
  http.Client? _client;
  bool _saving = false;
  bool get _busy => _client != null || _saving;

  @override
  void dispose() {
    _endCheck();
    _url.dispose();
    _password.dispose();
    _urlFocus.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Back to the form, saying [error], with the cursor in [field].
  void _edit(FocusNode field, [String? error]) {
    setState(() {
      _client = null;
      _saving = false;
      _error = error;
    });
    // The fields can take focus again only once they're rebuilt.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Not from under a screen the menu bar opened.
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
        field.requestFocus();
      }
    });
  }

  void _endCheck() {
    _client?.close();
    _client = null;
  }

  void _cancelCheck() {
    if (_saving) return;
    _endCheck();
    _edit(_urlFocus);
  }

  Future<void> _check() async {
    if (_busy) return;
    final url = normalizeReadingUrl(_url.text);
    final password = _password.text;
    if (url == null) {
      return _edit(_urlFocus, 'Enter an address like http://192.168.1.20:8081.');
    }
    if (password.isEmpty) return _edit(_passwordFocus, 'Enter a password.');
    final client = ref.read(readingHttpProvider)();
    setState(() {
      _client = client;
      _error = null;
    });
    final result = await checkReadingServer(client, url, password);
    if (_client != client) return; // cancelled, which closed it
    client.close();
    switch (result.problem) {
      case ReadingProblem.password:
        return _edit(_passwordFocus, 'The comic server refused the password.');
      case ReadingProblem.tooManyTries:
        return _edit(
            _passwordFocus,
            'Too many wrong passwords from this Mac. Wait a few minutes, then '
            'try again.');
      case ReadingProblem.unreachable:
        return _edit(
            _urlFocus,
            "Can't reach your comic server at $url. Check that it's on, and "
            'that this Mac is on the same network. Away from home you need a '
            'VPN, such as Tailscale.');
      case ReadingProblem.notComics:
        return _edit(_urlFocus, "$url answered, but it isn't a comic server.");
      case null:
    }
    setState(() {
      _client = null;
      _saving = true;
    });
    // This Mac's own server, by its address: then LCS keeps it right.
    final mac = ref.read(macServerProvider);
    final own = mac != null &&
        password == mac.password &&
        [mac.localUrl, 'http://localhost:${mac.port}', ...mac.urls]
            .contains(url);
    var saved = false;
    try {
      await ref.read(macServerClientProvider).setReadingServer(
          own ? mac.localUrl : url, password, result.issuesRead!,
          own: own);
      saved = true;
    } catch (e) {
      debugPrint('mac settings: $e');
    }
    if (!mounted) return;
    // After a failure too: the old server may have lost its password.
    ref.invalidate(_readingServerProvider);
    // The menu bar stays live: it can have opened a screen over this form, or
    // closed the form.
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (!saved) {
      return _edit(_urlFocus, "Couldn't save the comic server. Try again.");
    }
    route.isCurrent
        ? Navigator.pop(context)
        : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final note = TextStyle(fontSize: 13, color: context.scheme.t2);
    void typed(String _) => setState(() => _error = null);
    return PopScope(
      // Esc cancels a running check first, then closes.
      canPop: !_busy,
      onPopInvokedWithResult: (popped, _) {
        // Closed by a menu command: before the fade out ends.
        popped ? _endCheck() : _cancelCheck();
      },
      child: AlertDialog(
        backgroundColor: context.scheme.s1,
        scrollable: true,
        title: const Text('Comic server for Claude'),
        content: SizedBox(
          width: 360,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Enter the address and password that SpinRack uses for it on '
                  'your iPad or iPhone. $claudeSees',
                  style: note),
              const SizedBox(height: 12),
              TextField(
                controller: _url,
                focusNode: _urlFocus,
                enabled: !_busy,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.next,
                style: TextStyle(color: context.scheme.tx),
                decoration: const InputDecoration(labelText: 'Address'),
                onChanged: typed,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                focusNode: _passwordFocus,
                enabled: !_busy,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: context.scheme.tx),
                decoration: const InputDecoration(labelText: 'Password'),
                onChanged: typed,
                onSubmitted: (_) => _check(),
              ),
              if (normalizeReadingUrl(_url.text)?.startsWith('http:') ??
                  false) ...[
                const SizedBox(height: 12),
                Text("The password isn't encrypted on the network.",
                    style: note),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Semantics(
                  liveRegion: true,
                  child: Text(error,
                      style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.error)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _saving
                  ? null
                  : _client != null
                      ? _cancelCheck
                      : () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: _busy ? null : _check,
              child: Text(_busy ? 'Checking…' : 'Check and Save')),
        ],
      ),
    );
  }
}
