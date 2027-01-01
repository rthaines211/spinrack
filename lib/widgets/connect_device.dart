import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/mac_window.dart';
import '../config/server_url.dart';
import '../config/scheme.dart';
import '../config/shop_colors.dart';
import '../config/spinrack_links.dart';
import '../models/seen_device.dart';
import '../providers/connected_devices_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../services/connection_check.dart';
import '../services/mac_server.dart';
import 'copy_button.dart';
import 'drawn_steps.dart';
import 'get_spinrack.dart';
import 'mac_actions.dart';
import 'mac_devices.dart';
import 'other_ways_in.dart';
import 'server_problem.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// What a new address does to a device whose SpinRack can't tell yet that it's
/// the same LCS.
const oldSpinRackWarning = 'SpinRack 1.2 and older removes its downloaded '
    "comics when you change its server's address.";

/// Makes the client for one check of the connection. Tests override it.
final connectionHttpProvider =
    Provider<http.Client Function()>((_) => http.Client.new);

const _passwordInCodePref = 'mac_code_has_password';

/// Whether LCS's scan code carries the password; on until the user picks the
/// address alone.
class PasswordInCodeNotifier extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPrefsProvider).getBool(_passwordInCodePref) ?? true;

  void set(bool on) {
    state = on;
    ref.read(sharedPrefsProvider).setBool(_passwordInCodePref, on);
  }
}

final passwordInCodeProvider =
    NotifierProvider<PasswordInCodeNotifier, bool>(PasswordInCodeNotifier.new);

/// What a device needs to connect: the scan code (with or without the
/// password, the user's choice), the address and the password. While there is
/// no server to reach it says where the code will be and offers the button
/// that gets there. Above it are the devices that have connected
/// ([connectedDevicesProvider]), asked for while this is on screen.
///
/// "Get SpinRack" swaps all of that for the App Store's code, for someone who
/// has LCS but not the app. Only one code is ever on screen, so nobody scans
/// the wrong one.
class ConnectDevice extends ConsumerStatefulWidget {
  /// How long a code with the password stays up after Show Code.
  static const showFor = Duration(minutes: 2);

  /// How often the server is asked who has connected.
  static const askEvery = Duration(seconds: 4);

  final MacServerStatus status;

  /// Whether [ScanSteps] go above the code. Off where the page says them.
  final bool steps;

  /// Whether the page itself lists what keeps the server from starting. Else
  /// it shows here, with the button that helps.
  final bool problemsAbove;

  /// Shows one line instead: the device that read last, and the button that
  /// opens the rest.
  final bool folded;
  const ConnectDevice(
      {super.key,
      required this.status,
      this.steps = true,
      this.problemsAbove = false,
      this.folded = false});

  @override
  ConsumerState<ConnectDevice> createState() => _ConnectDeviceState();
}

class _ConnectDeviceState extends ConsumerState<ConnectDevice> {
  bool _showPassword = false;

  /// Whether the App Store's code is up instead of the server's.
  bool _getApp = false;

  /// For someone whose SpinRack is too old to scan, with [_getApp].
  bool _update = false;

  /// Running while a code that holds the password is on screen.
  Timer? _shown;

  /// What lets the scanning device in: a key made for this code, or the
  /// password with an LCS that has none. Kept while the code shows, so a new
  /// address keeps the key.
  Future<String>? _access;
  String? _keyId;
  String? _qrFor;
  Future<Uint8List>? _qr;

  late final Timer _asking;

  @override
  void initState() {
    super.initState();
    _asking = Timer.periodic(ConnectDevice.askEvery, (_) => _ask());
    WidgetsBinding.instance.addPostFrameCallback((_) => _ask());
  }

  /// Not while another page is in front or the window is closed.
  void _ask() {
    if (!mounted || !widget.status.isUp || !Visibility.of(context)) return;
    if (!macWindowSeen.value) return;
    final app = WidgetsBinding.instance.lifecycleState;
    if (app == AppLifecycleState.hidden || app == AppLifecycleState.paused) {
      return;
    }
    ref.read(connectedDevicesProvider.notifier).refresh();
  }

  @override
  void dispose() {
    _asking.cancel();
    _shown?.cancel();
    super.dispose();
  }

  void _showCode() => setState(() {
        _shown?.cancel();
        _shown = Timer(ConnectDevice.showFor, _hideCode);
      });

  void _setGetApp(bool on, {bool update = false}) {
    _hideCode();
    setState(() {
      _getApp = on;
      _update = update;
    });
  }

  /// The code large, over the page. It closes when the code hides.
  BuildContext? _large;

  Future<void> _showLarge(String address) async {
    await showShopDialog<void>(context, plain: true, builder: (dialog) {
      _large = dialog;
      return _LargeCode(qr: _qr!, address: address);
    });
    _large = null;
  }

  void _drawAgain() => setState(_forget);

  void _forget() {
    _qrFor = _qr = null;
    _access = null;
    _keyId = null;
  }

  Future<String> _makeKey(String password) async {
    final made = await ref.read(apiClientProvider).makeDeviceKey();
    _keyId = made?.id;
    return made?.key ?? password;
  }

  bool _sending = false;
  String? _sendFailed;

  /// A link with a key of its own. It has to be a new one: a code on screen
  /// is for another device.
  Future<void> _airDrop(String address) async {
    final mac = ref.read(macServerClientProvider);
    setState(() {
      _sending = true;
      _sendFailed = null;
    });
    String? failed;
    try {
      final made = await ref.read(apiClientProvider).makeDeviceKey();
      if (made == null ||
          !await mac.airDrop(serverCodeText(address, made.key,
              name: widget.status.macName))) {
        failed = "AirDrop isn't available. Turn on Wi-Fi and Bluetooth on this "
            'Mac, then try again.';
      }
    } catch (_) {
      failed = "Couldn't make the link. Try again.";
    }
    if (!mounted) return;
    setState(() {
      _sending = false;
      _sendFailed = failed;
    });
  }

  /// The page is left: nothing secret stays on it.
  void _putAway() {
    _hideCode();
    if (_showPassword) setState(() => _showPassword = false);
  }

  void _hideCode() {
    if (_large case final large? when large.mounted) Navigator.pop(large);
    _large = null;
    if (_shown == null) return;
    _shown?.cancel();
    setState(() {
      _shown = null;
      _forget();
    });
  }

  @override
  Widget build(BuildContext context) {
    // The page stays mounted behind the others: don't come back to a code
    // left open.
    ref.listen(navigationProvider, (_, _) => _putAway());
    // The code has done its work once a device it hadn't seen is in.
    ref.listen(connectedDevicesProvider, (before, now) {
      if (before == null || now == null) return;
      final known = {for (final d in before) d.id};
      // Or one it knew has taken the code's key, which is then no one else's.
      if (now.any((d) =>
          !known.contains(d.id) || d.keyId != null && d.keyId == _keyId)) {
        _hideCode();
      }
    });
    if (_getApp) {
      return GetSpinRack(
          onBack: () => _setGetApp(false), update: _update);
    }
    final c = ShopColors.watch(ref, context);
    final devices = ref.watch(connectedDevicesProvider) ?? const [];
    if (widget.folded) return _Folded(devices: devices);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.status.isUp && devices.isNotEmpty) ...[
        _Connected(devices: devices),
        const SizedBox(height: 14),
      ],
      if (widget.steps && widget.status.isUp) ...[
        ScanSteps(onUpdate: () => _setGetApp(true, update: true)),
        const SizedBox(height: 12),
      ],
      _connect(context),
      const SizedBox(height: 14),
      Divider(height: 1, color: c.hair),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: Text("Don't have SpinRack yet? It's a free app.",
              style: TextStyle(fontSize: 13, color: c.t2)),
        ),
        const SizedBox(width: 12),
        ShopButton('Get SpinRack', onPressed: () => _setGetApp(true)),
      ]),
    ]);
  }

  Widget _connect(BuildContext context) {
    final s = widget.status;
    final c = ShopColors.watch(ref, context);
    final mac = ref.read(macServerClientProvider);

    if (!s.isUp) {
      _shown?.cancel();
      _shown = null;
      _forget();
      // While the server is off for a reason, Start Server alone does nothing
      // that shows. A drive that is out matters only when it's the only one.
      final problems = [
        for (final p in serverProblems(s, 0))
          if (s.state == 'offline' || p.kind != ServerProblemKind.offline) p,
      ];
      if (problems.isNotEmpty && !widget.problemsAbove) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _Waiting(
                line: 'Your scan code shows here once the server is running.'),
            const SizedBox(height: 12),
            for (final p in problems)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ServerProblemRow(problem: p, tryAgain: true),
              ),
          ],
        );
      }
      final (String line, String? label, VoidCallback? onPressed) =
          switch (s.state) {
        'starting' => ('Your scan code shows here in a moment.', null, null),
        'offline' => (
            'Your scan code shows here once a comics folder is back.',
            null, // Retry is in Needs attention, on the same page
            null
          ),
        _ when s.folders.isEmpty => (
            'Your scan code shows here once LCS has a comics folder.',
            'Add Folder…',
            () => addComicsFolder(context)
          ),
        'stopped' when problems.isNotEmpty => (
            "The server can't start. Needs attention, on this page, says why. "
                'After that your scan code shows here.',
            null,
            null
          ),
        _ => (
            'The server is off. Start it, and your scan code shows here.',
            'Start Server',
            mac.start
          ),
      };
      return _Waiting(line: line, label: label, onPressed: onPressed);
    }
    final address = s.address?.url;
    if (address == null) {
      return const _Waiting(
          line: "This Mac isn't on a network right now. Connect it to Wi-Fi, "
              'and your scan code shows here.');
    }

    // No password to put in: the keychain didn't give it.
    final withPassword = ref.watch(passwordInCodeProvider) && s.password.isNotEmpty;
    final hidden = withPassword && _shown == null;
    if (!hidden) {
      final text = withPassword
          ? serverCodeText(address, s.password, name: s.macName)
          : address;
      if (text != _qrFor) {
        _qrFor = text;
        _qr = withPassword
            ? (_access ??= _makeKey(s.password)).then((access) =>
                mac.qrCode(serverCodeText(address, access, name: s.macName)))
            : mac.qrCode(text);
      }
    }

    Widget field(String label, String value, List<Widget> actions) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: c.t2)),
            const SizedBox(height: 1),
            SelectableText(value,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: actions),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s.password.isNotEmpty) ...[
          RadioGroup<bool>(
            groupValue: withPassword,
            onChanged: (on) {
              _hideCode();
              ref.read(passwordInCodeProvider.notifier).set(on ?? true);
            },
            child: const Column(children: [
              _CodeChoice(
                value: true,
                title: 'Code that lets a device in',
                line: 'One scan connects one device, with a key of its own. '
                    'Until then, anyone who sees this code can get into your '
                    'server.',
              ),
              _CodeChoice(
                value: false,
                title: 'Code with the address only',
                line: 'You type the password on your device. This code alone '
                    "doesn't let anyone in.",
              ),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Column(children: [
            CodeBox(
                qr: hidden ? null : _qr,
                onShow: _showCode,
                onLarger: () => _showLarge(address),
                onRetry: _drawAgain,
                instead: 'Try again, or type the address in SpinRack.'),
            if (withPassword && !hidden) ...[
              const SizedBox(height: 6),
              ShopButton('Hide Code', onPressed: _hideCode),
            ],
          ]),
          const SizedBox(width: 18),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              field('Address', address, [CopyButton(address)]),
              if (s.networks.length > 1) ...[
                const SizedBox(height: 8),
                _Networks(networks: s.networks, used: s.address!),
              ],
              const SizedBox(height: 10),
              field('Password', _showPassword ? s.password : '••••••', [
                ShopButton(_showPassword ? 'Hide' : 'Show',
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword)),
                CopyButton(s.password),
              ]),
            ]),
          ),
        ]),
        if (spinRackLinks && s.password.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Text(
                  _sendFailed ??
                      'No camera? Send the connection to your own iPad or '
                          'iPhone. The link lets one device into your server, '
                          'for 15 minutes.',
                  style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            ),
            const SizedBox(width: 12),
            ShopButton('AirDrop…',
                onPressed: _sending ? null : () => _airDrop(address)),
          ]),
        ],
        const SizedBox(height: 14),
        // A new address or password: the last answer was about the old one.
        _CheckConnection(
            key: ValueKey((address, s.password)),
            address: s.numericAddress?.url ?? address,
            shown: address,
            password: s.password),
      ],
    );
  }
}

/// Which of the Mac's networks the code is for, when it is on several.
class _Networks extends ConsumerWidget {
  final List<MacNetwork> networks;
  final MacNetwork used;
  const _Networks({required this.networks, required this.used});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final mac = ref.read(macServerClientProvider);
    // Two with one name (two docks, say) are told apart by their address.
    String label(MacNetwork n) =>
        networks.where((o) => o.name == n.name).length > 1
            ? '${n.shownName} ${Uri.parse(n.url).host}'
            : n.shownName;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
          used.lasting
              ? "This Mac's name goes on working when your router gives the "
                  'Mac a new number. It suits a device that has never '
                  'connected to this Mac. $oldSpinRackWarning'
              : used.tailscale
              ? 'For a device that has Tailscale too, at home or away.'
              : used.vpn
              ? 'Only for a device on the same VPN.'
              : 'Pick the network your device is on:',
          style: TextStyle(fontSize: 12, color: c.t2)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final n in networks)
          Semantics(
            selected: n.id == used.id,
            inMutuallyExclusiveGroup: true,
            child: ShopButton(label(n),
                primary: n.id == used.id, onPressed: () => mac.useNetwork(n.id)),
          ),
      ]),
    ]);
  }
}

/// Tries this Mac's own address and password and names the first thing that is
/// wrong; "Can't connect?" beside it has what only the device can tell.
class _CheckConnection extends ConsumerStatefulWidget {
  final String address, password;

  /// The address people see, for "Use Another App".
  final String shown;
  const _CheckConnection(
      {super.key,
      required this.address,
      required this.shown,
      required this.password});

  @override
  ConsumerState<_CheckConnection> createState() => _CheckConnectionState();
}

class _CheckConnectionState extends ConsumerState<_CheckConnection> {
  bool _busy = false, _done = false;
  ConnectionFault? _fault;
  final _answer = GlobalKey();

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _done = false;
    });
    final client = ref.read(connectionHttpProvider)();
    final fault = await checkConnection(client,
        address: widget.address,
        username: macServerUsername,
        password: widget.password,
        firewall: ref.read(macServerClientProvider).firewall);
    client.close();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = true;
      _fault = fault;
    });
    // It comes under the button, which is often the last thing in the window.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final answer = _answer.currentContext;
      if (answer == null || !answer.mounted) return;
      Scrollable.ensureVisible(answer,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: MediaQuery.disableAnimationsOf(answer)
              ? Duration.zero
              : const Duration(milliseconds: 200));
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final fault = _fault;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
        spacing: 14,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ShopButton(_busy ? 'Checking…' : 'Check Connection',
              onPressed: _busy ? null : _check),
          ShopLink("Can't connect?",
              onTap: () => showShopPanel<void>(context,
                  width: 440, child: const _CantConnect())),
          if (widget.password.isNotEmpty)
            ShopLink('No camera?',
                tooltip: 'Six digits to type instead of the scan code',
                onTap: () => showShopPanel<void>(context,
                    width: 440, child: SixDigits(address: widget.shown))),
          ShopLink('Away from Home',
              tooltip: 'How to read over another network',
              onTap: () => showShopPanel<void>(context,
                  width: 480, child: const AwayFromHome())),
          ShopLink('Use Another App',
              tooltip: 'The address for KOReader and other reading apps',
              onTap: () => showShopPanel<void>(context,
                  width: 440,
                  child: _OtherApps(address: '${widget.shown}/opds/'))),
        ],
      ),
      if (_done)
        Padding(
          key: _answer,
          padding: const EdgeInsets.only(top: 10, bottom: 10),
          child: Semantics(
            liveRegion: true,
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(
                  fault == null
                      ? Icons.check_circle_rounded
                      : Icons.warning_amber_rounded,
                  size: 18,
                  color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fault?.title ?? 'This Mac is ready',
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: c.tx)),
                      const SizedBox(height: 1),
                      Text(
                          fault?.line ??
                              "Its address and password work. If your device "
                                  "still can't get in, see Can't connect?",
                          style: TextStyle(
                              fontSize: 13, height: 1.4, color: c.t2)),
                    ]),
              ),
            ]),
          ),
        ),
    ]);
  }
}

/// The usual reasons a device doesn't reach this Mac, likeliest first.
const cantConnectReasons = [
  (
    'Another network',
    'Your iPad or iPhone and this Mac must be on the same home network. On '
        'the device, look in Settings → Wi-Fi.'
  ),
  (
    'A guest network',
    'Guest Wi-Fi often keeps devices apart. Use your main Wi-Fi on both.'
  ),
  (
    'A VPN',
    'Turn off any VPN on your device and on this Mac, then try again.'
  ),
  (
    'No permission on the device',
    'Open Settings → Privacy & Security → Local Network and turn on SpinRack.'
  ),
];

class _CantConnect extends ConsumerWidget {
  const _CantConnect();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading("Can't connect?", size: 20),
          for (final (title, line) in cantConnectReasons) ...[
            const SizedBox(height: 12),
            Text(title,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 2),
            Text(line,
                style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
          ],
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}

/// What a reading app other than SpinRack needs.
class _OtherApps extends ConsumerWidget {
  final String address;
  const _OtherApps({required this.address});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    Widget row(String label, String value, {bool copy = false}) => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(children: [
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: TextStyle(fontSize: 12, color: c.t2)),
                    const SizedBox(height: 1),
                    SelectableText(value,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: c.tx)),
                  ]),
            ),
            if (copy) ...[const SizedBox(width: 12), CopyButton(value)],
          ]),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ShopHeading('Use Another App', size: 20),
          const SizedBox(height: 6),
          Text(
              'KOReader and other apps that read OPDS catalogs can use LCS too. '
              'Add a catalog there with:',
              style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
          row('Address', address, copy: true),
          row('Username', macServerUsername, copy: true),
          row('Password', 'The one LCS shows, or your guest password'),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}

/// The scan code as large as the window lets it be, for a camera that can't
/// read the small one.
class _LargeCode extends StatelessWidget {
  final Future<Uint8List> qr;
  final String address;
  const _LargeCode({required this.qr, required this.address});

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    // Under it: the address and Close.
    final side = (window.shortestSide - 170).clamp(156.0, 520.0);
    return Dialog(
      backgroundColor: context.scheme.s1,
      insetPadding: const EdgeInsets.all(24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CodeBox(qr: qr, onShow: () {}, side: side),
          const SizedBox(height: 12),
          SizedBox(
            width: side,
            child: Row(children: [
              Expanded(
                child: Text(address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: context.scheme.t2)),
              ),
              const SizedBox(width: 12),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// "3:14 PM" today, "Dec 22" before that.
String _shortWhen(BuildContext context, DateTime at) =>
    DateUtils.isSameDay(at, clock.now())
        ? TimeOfDay.fromDateTime(at).format(context)
        : MaterialLocalizations.of(context).formatShortMonthDay(at);

/// What a device reads or read last: "Reading Saga #12", "Last read 3:14 PM",
/// or when it connected, for one that hasn't read.
String lastReadLine(BuildContext context, SeenDevice d) => switch (d.read) {
      null => lastConnectedLine(context, d.lastSeen),
      (:final title, reading: true, at: _) => 'Reading $title',
      (:final at, reading: false, title: _) =>
        'Last read ${_shortWhen(context, at)}',
    };

/// Devices by when they last read, those that never did last.
List<SeenDevice> byLastRead(List<SeenDevice> devices) {
  final never = DateTime(0);
  return [...devices]..sort((a, b) {
      final c = (b.read?.at ?? never).compareTo(a.read?.at ?? never);
      return c != 0 ? c : b.lastSeen.compareTo(a.lastSeen);
    });
}

/// The connect card once it has done its work.
class _Folded extends ConsumerWidget {
  final List<SeenDevice> devices;
  const _Folded({required this.devices});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final last = byLastRead(devices).firstOrNull;
    final more = devices.length - 1;
    return Row(children: [
      Icon(Icons.check_circle_rounded, size: 18, color: c.accent),
      const SizedBox(width: 8),
      Expanded(
        child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: last?.shownName ?? 'Your devices are connected',
                  style: TextStyle(fontWeight: FontWeight.w600, color: c.tx)),
              if (last != null) TextSpan(text: '  ${lastReadLine(context, last)}'),
              if (more > 0) TextSpan(text: ', and $more more'),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: c.t2)),
      ),
      const SizedBox(width: 12),
      ShopButton('Connect a Device',
          onPressed: ref.read(connectFoldedProvider.notifier).open),
    ]);
  }
}

/// "Connected just now", "Last connected 3:14 PM" today, "Last connected
/// Dec 22" before that.
String lastConnectedLine(BuildContext context, DateTime at) {
  final now = clock.now();
  // The server notes a device at most once a minute.
  if (now.difference(at) < const Duration(minutes: 2)) {
    return 'Connected just now';
  }
  return 'Last connected ${_shortWhen(context, at)}';
}

/// The devices that have connected, the last one first.
class _Connected extends ConsumerWidget {
  static const _most = 3;
  final List<SeenDevice> devices;
  const _Connected({required this.devices});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final more = devices.length - _most;
    return Semantics(
      liveRegion: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final d in devices.take(_most))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              Icon(Icons.check_circle_rounded, size: 18, color: c.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(TextSpan(children: [
                  TextSpan(
                      text: d.shownName,
                      style: TextStyle(
                          fontWeight: FontWeight.w600, color: c.tx)),
                  TextSpan(text: '  ${lastConnectedLine(context, d.lastSeen)}'),
                ]), style: TextStyle(fontSize: 13, color: c.t2)),
              ),
            ]),
          ),
        Padding(
          padding: const EdgeInsets.only(left: 26, top: 2),
          child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (more > 0)
                  Text('and $more more',
                      style: TextStyle(fontSize: 13, color: c.t2)),
                ShopLink('All Devices…', onTap: () => showDevices(context)),
              ]),
        ),
      ]),
    );
  }
}

/// Where the code will be, and the button that gets there.
class _Waiting extends ConsumerWidget {
  final String line;
  final String? label;
  final VoidCallback? onPressed;
  const _Waiting({required this.line, this.label, this.onPressed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Row(children: [
      Icon(Icons.qr_code_2_rounded, size: 44, color: c.t2),
      const SizedBox(width: 14),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(line, style: TextStyle(fontSize: 13, height: 1.4, color: c.tx)),
          if (label case final label?) ...[
            const SizedBox(height: 8),
            ShopButton(label, onPressed: onPressed, primary: true),
          ],
        ]),
      ),
    ]);
  }
}

/// One of the two codes, with what it does.
class _CodeChoice extends ConsumerWidget {
  final bool value;
  final String title, line;
  const _CodeChoice(
      {required this.value, required this.title, required this.line});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    // Not a RadioListTile: it reports a height too small for the card's
    // IntrinsicHeight once its line wraps.
    return MergeSemantics(
      child: InkWell(
        canRequestFocus: false, // the radio takes the keyboard
        borderRadius: BorderRadius.circular(6),
        onTap: () => RadioGroup.maybeOf<bool>(context)?.onChanged(value),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox.square(
              dimension: 18,
              child: Radio<bool>(
                value: value,
                activeColor: c.accent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity:
                    const VisualDensity(horizontal: -4, vertical: -4),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                  const SizedBox(height: 1),
                  Text(line,
                      style:
                          TextStyle(fontSize: 12, height: 1.35, color: c.t2)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

bool _scanCodeOpen = false;

/// The scan code in a panel over whatever is in front (LCS → Show Scan Code…).
/// After a change that every device needs, [changed] names what is new:
/// 'password' or 'address'. [note] is a line of its own, above the code.
Future<void> showScanCode(BuildContext context, {String? changed, String? note}) async {
  if (_scanCodeOpen) return;
  _scanCodeOpen = true;
  try {
    await showShopPanel<void>(context, width: 460, child: _ScanCodePanel(changed, note));
  } finally {
    _scanCodeOpen = false;
  }
}

class _ScanCodePanel extends ConsumerWidget {
  final String? changed, note;
  const _ScanCodePanel(this.changed, this.note);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(macServerProvider);
    final c = ShopColors.watch(ref, context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading(
              changed == null
                  ? 'Connect your iPad or iPhone'
                  : 'Connect your devices again',
              size: 20),
          const SizedBox(height: 6),
          if (changed != null) ...[
            Text(
                changed == 'password'
                    ? 'Devices that use the password need the new one. In '
                        'SpinRack, go to Servers, edit this server, and scan '
                        'this code. Devices with a key of their own stay '
                        'connected.'
                    : 'Every iPad and iPhone needs the new $changed. In '
                        'SpinRack, go to Servers, edit this server, and scan '
                        'this code.',
                style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            const SizedBox(height: 12),
          ],
          if (note case final note?) ...[
            Text(note, style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            const SizedBox(height: 12),
          ],
          if (s == null)
            Text('Checking the server…',
                style: TextStyle(fontSize: 13, color: c.t2))
          else
            ConnectDevice(status: s, steps: changed == null),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
