import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/server_source.dart';
import '../providers/navigation_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/server_actions.dart';
import '../screens/cloud_screens.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/cloud/clouds.dart';
import '../services/cloud/network_drive.dart';
import 'cloud_button.dart' show mayAddServer;
import 'look_controls.dart';
import 'look_library.dart' show lookMargin;
import 'look_parts.dart';
import 'look_setup.dart' show LookTextBox;
import 'look_stats.dart' show LookPageHead;
import 'look_theme.dart';

/// iPhone and iPad only, like the clouds.
bool get offersNetworkDrives => !isAndroid && !isMac;

/// "Open a network drive": a shared folder of a Mac, a PC or a NAS.
class NetworkDriveButton extends ConsumerWidget {
  const NetworkDriveButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!offersNetworkDrives) return const SizedBox.shrink();
    const label = 'Open a network drive';
    void tap() {
      if (mayAddServer(context, ref)) _addNetworkDrive(context, ref);
    }

    return ref.watch(newLookProvider)
        ? LookPlainButton(label, icon: Icons.lan_outlined, onTap: tap)
        : OutlinedButton.icon(
            icon: Icon(Icons.lan_outlined, color: context.scheme.t2),
            label: Text(label, style: TextStyle(color: context.scheme.tx)),
            onPressed: tap,
          );
  }
}

/// Sign in, pick the folder, and the Library opens on it.
Future<void> _addNetworkDrive(BuildContext context, WidgetRef ref) async {
  final navigator = Navigator.of(context);
  final actions = ref.read(serverActionsProvider);
  final go = ref.read(navigationProvider.notifier);
  final id = actions.nextCloudId();
  NetworkDrive? opened;
  await navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/network/login'),
    builder: (_) => NetworkLoginPage(
      sourceId: id,
      onSignedIn: (drive, login) async {
        opened?.close();
        opened = drive;
        await navigator.push(MaterialPageRoute<void>(
          settings: const RouteSettings(name: '/cloud/folder'),
          builder: (_) => CloudFolderPage(
            drive: drive,
            cloud: SourceType.networkDrive.label,
            onPick: (folder) async {
              await actions.addCloud(
                  id: id,
                  type: SourceType.networkDrive,
                  account: (id: login.label, label: login.label),
                  folder: folder,
                  tokens: login.tokens);
              go.go(NavDestination.library);
              if (navigator.mounted) navigator.popUntil((r) => r.isFirst);
            },
          ),
        ));
      },
    ),
  ));
  // The Library has a connection of its own.
  opened?.close();
}

/// A new address, name or password for [source]. Its folder stays, so its
/// comics and where you were in them do too.
Future<void> editNetworkDrive(
    BuildContext context, WidgetRef ref, ServerSource source) async {
  final navigator = Navigator.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final actions = ref.read(serverActionsProvider);
  final kept = NetworkLogin.decode(await Clouds.tokens.read(source.id));
  if (!navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/network/login'),
    builder: (_) => NetworkLoginPage(
      sourceId: source.id,
      initial: kept,
      onSignedIn: (drive, login) async {
        drive.close();
        await actions.signedInAgain(source, login.tokens, account: login.label);
        if (navigator.mounted) navigator.pop();
        if (messenger.mounted) {
          messenger.showSnackBar(
              noteBar(messenger.context, 'Signed in to ${login.host}.'));
        }
      },
    ),
  ));
}

/// Where the drive is and who you are to it. [onSignedIn] runs once the drive
/// said yes.
class NetworkLoginPage extends ConsumerStatefulWidget {
  final String sourceId;
  final NetworkLogin? initial;
  final Future<void> Function(NetworkDrive drive, NetworkLogin login)
      onSignedIn;
  const NetworkLoginPage(
      {super.key,
      required this.sourceId,
      this.initial,
      required this.onSignedIn});

  @override
  ConsumerState<NetworkLoginPage> createState() => _NetworkLoginPageState();
}

class _NetworkLoginPageState extends ConsumerState<NetworkLoginPage> {
  late final _address = TextEditingController(text: widget.initial?.address);
  late final _user = TextEditingController(text: widget.initial?.user);
  // Asked again: a saved one is never shown.
  final _password = TextEditingController();
  late final _fields = Listenable.merge([_address, _user, _password]);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _address.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    if (_busy) return;
    final login = NetworkLogin.parse(_address.text,
        user: _user.text, password: _password.text);
    if (login == null) {
      setState(() => _error = 'That isn\'t an address SpinRack can open. Try '
          'one like nas.local or 192.168.1.20.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final drive = Clouds.drive(SourceType.networkDrive, widget.sourceId,
        signedIn: login.tokens) as NetworkDrive;
    try {
      await drive.account();
      // Now, not on the next page: here the address can be changed.
      await drive.list(drive.root);
    } on CloudException catch (e) {
      drive.close();
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _said(e.problem, login);
        });
      }
      return;
    }
    if (!mounted) return drive.close();
    setState(() => _busy = false);
    await widget.onSignedIn(drive, login);
  }

  static String _said(CloudProblem problem, NetworkLogin login) =>
      switch (problem) {
        CloudProblem.signIn => login.user.isEmpty
            ? '${login.host} doesn\'t let guests in. Type a name and password.'
            : '${login.host} didn\'t take that name and password. On a Mac, '
                'also go to System Settings, General, Sharing. Click the info '
                'button beside File Sharing, then Options, and tick your name '
                'under Windows File Sharing.',
        CloudProblem.network =>
          'Couldn\'t reach ${login.host}. Check that it\'s on, that you\'re on '
              'the same Wi-Fi, and that SpinRack is allowed in Settings, '
              'Privacy & Security, Local Network. Its number, like '
              '192.168.1.20, can work when its name doesn\'t.',
        CloudProblem.gone when login.folder.isNotEmpty =>
          '${login.host} has no folder ${login.folder}, or you\'re not '
              'allowed to see it.',
        _ when login.folder.isEmpty =>
          '${login.host} won\'t say what it shares. Add the folder\'s name to '
              'the address, like ${login.host}/Comics.',
        _ => '${login.host} doesn\'t work with SpinRack. It may allow only '
            'encrypted connections (SMB 3), which SpinRack can\'t do yet.',
      };

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final margin = lookMargin(context);
    return Scaffold(
      backgroundColor: s.bg,
      body: ListView(
        padding:
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [
          LookPageHead(
              widget.initial == null ? 'Network drive' : 'Sign in again'),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: margin),
            child: Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: AutofillGroup(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                          'Read from a folder that a Mac, a PC or a NAS shares '
                          'on your Wi-Fi. SpinRack only reads it.',
                          style: TextStyle(
                              fontSize: 16.5, height: 1.35, color: s.t2)),
                      LookTextBox(
                          controller: _address,
                          label: 'Address',
                          hint: 'nas.local or 192.168.1.20',
                          keyboard: TextInputType.url,
                          onSubmitted: (_) => _connect()),
                      LookTextBox(
                          controller: _user,
                          label: 'Username',
                          hint: 'Empty for a guest',
                          keyboard: TextInputType.emailAddress,
                          onSubmitted: (_) => _connect()),
                      LookTextBox(
                          controller: _password,
                          label: 'Password',
                          obscure: true,
                          onSubmitted: (_) => _connect()),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(error,
                                style: TextStyle(
                                    fontSize: 15.5,
                                    height: 1.35,
                                    fontWeight: FontWeight.w600,
                                    color: lookBad(s))),
                          ),
                        ),
                      const SizedBox(height: 18),
                      ListenableBuilder(
                        listenable: _fields,
                        builder: (context, _) => LookButton(
                          label: _busy ? 'Connecting…' : 'Connect',
                          colors: highlightStripe(ref),
                          busy: _busy,
                          onTap: _address.text.trim().isEmpty ? null : _connect,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
