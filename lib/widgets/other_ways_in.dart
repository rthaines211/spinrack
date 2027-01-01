import 'dart:async';

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/server_url.dart';
import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/mac_server.dart';
import 'connect_device.dart' show ConnectDevice, oldSpinRackWarning;
import 'copy_button.dart';
import 'get_spinrack.dart';
import 'server_problem.dart' show stayAwakeAdvice;
import 'shop_parts.dart';

/// Where Tailscale is downloaded, for every kind of device.
const tailscaleUrl = 'https://tailscale.com/download';

/// A panel's title, its [children] and Close.
class _Panel extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Panel({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ShopHeading(title, size: 20),
            ...children,
            const SizedBox(height: 18),
            Align(
              alignment: Alignment.centerRight,
              child:
                  ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ),
          ],
        ),
      );
}

class _Words extends ConsumerWidget {
  final String text;
  final bool strong;
  const _Words(this.text, {this.strong = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Text(text,
        style: TextStyle(
            fontSize: 13,
            height: 1.4,
            fontWeight: strong ? FontWeight.w600 : null,
            color: strong ? c.tx : c.t2));
  }
}

class _Numbered extends StatelessWidget {
  final List<String> steps;
  const _Numbered(this.steps);

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (i, step) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 20, child: _Words('${i + 1}.', strong: true)),
              Expanded(child: _Words(step)),
            ]),
          ),
      ]);
}

/// Six digits for a device that can't scan. They are typed on a page of LCS's
/// own, which gives that device a key. They work once, for five minutes, and
/// only while this is open.
class SixDigits extends ConsumerStatefulWidget {
  static const askEvery = Duration(seconds: 3);

  /// The server's address, as people see it.
  final String address;
  const SixDigits({super.key, required this.address});

  @override
  ConsumerState<SixDigits> createState() => _SixDigitsState();
}

class _SixDigitsState extends ConsumerState<SixDigits> {
  late final ApiClient _api = ref.read(apiClientProvider);
  ({String code, DateTime until})? _made;

  /// Why there are no digits: `making`, `older`, `failed`, or what the server
  /// says became of them.
  String _state = 'making';
  Timer? _asking;

  @override
  void initState() {
    super.initState();
    _make();
  }

  @override
  void dispose() {
    _asking?.cancel();
    if (_made != null) unawaited(_api.dropConnectCode().catchError((_) {}));
    super.dispose();
  }

  Future<void> _make() async {
    setState(() => _state = 'making');
    ({String code, DateTime until})? made;
    var state = 'waiting';
    try {
      made = await _api.makeConnectCode();
      if (made == null) state = 'older';
    } catch (_) {
      state = 'failed'; // never with what it said: that can hold the digits
    }
    if (!mounted) {
      if (made != null) unawaited(_api.dropConnectCode().catchError((_) {}));
      return;
    }
    setState(() {
      _made = made;
      _state = state;
    });
    if (made == null) return;
    _asking?.cancel();
    _asking = Timer.periodic(SixDigits.askEvery, (_) => _ask());
  }

  Future<void> _ask() async {
    final String state;
    try {
      state = await _api.connectCodeState();
    } catch (_) {
      return; // asked again soon
    }
    if (!mounted || state == 'waiting' || _made == null) return;
    _asking?.cancel();
    setState(() {
      _made = null;
      _state = state;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final page = '${widget.address}/connect';
    final made = _made;
    return _Panel(title: 'Connect with six digits', children: [
      const SizedBox(height: 6),
      if (made != null) ...[
        const _Words('For a device that can\'t scan a code.'),
        _Numbered([
          'On that device, open a browser and go to the address below.',
          'Type the six digits there.',
          'The page then gives you an address and a key. Put them into '
              'SpinRack, the key where it asks for the password.',
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: SelectableText(page,
                style: TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600, color: c.tx)),
          ),
          const SizedBox(width: 12),
          CopyButton(page),
        ]),
        const SizedBox(height: 10),
        Semantics(
          label: 'Six digits: ${made.code.split('').join(' ')}',
          excludeSemantics: true,
          child: Text('${made.code.substring(0, 3)} ${made.code.substring(3)}',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 40,
                  height: 1.3,
                  letterSpacing: 4,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: c.tx)),
        ),
        const SizedBox(height: 4),
        _Words('They let one device in, until '
            '${TimeOfDay.fromDateTime(made.until).format(context)} or until you '
            'close this. Show them to nobody else.'),
      ] else if (_state == 'making')
        const _Words('Making six digits…')
      else if (_state == 'older')
        const _Words("This server can't do that yet. Type the address and the "
            'password in SpinRack instead.')
      else ...[
        Semantics(
          liveRegion: true,
          child: _Words(switch (_state) {
            'used' => 'The digits were used. Finish on that device: put the '
                "page's address and key into SpinRack. If it wasn't you, "
                'choose All Devices… on the Server page and remove it.',
            'too_many_tries' => 'Someone typed wrong digits five times, so '
                'they no longer work.',
            'expired' => 'The five minutes are over.',
            'none' => 'These digits no longer work.',
            _ => "Couldn't make six digits. Check that the server is running.",
          }),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: ShopButton(_state == 'failed' ? 'Try Again' : 'New Digits',
              primary: _state != 'used', onPressed: _make),
        ),
      ],
    ]);
  }
}

/// Reading over another network: with Tailscale on this Mac, the address that
/// works there and a scan code of its own; without, how to get that far. LCS
/// only looks at this Mac's networks. It changes nothing in Tailscale or macOS.
class AwayFromHome extends ConsumerStatefulWidget {
  const AwayFromHome({super.key});

  @override
  ConsumerState<AwayFromHome> createState() => _AwayFromHomeState();
}

class _AwayFromHomeState extends ConsumerState<AwayFromHome> {
  Timer? _shown;
  Future<Uint8List>? _qr;
  String? _qrFor;

  @override
  void dispose() {
    _shown?.cancel();
    super.dispose();
  }

  void _hide() {
    _shown?.cancel();
    setState(() => _shown = _qr = _qrFor = null);
  }

  /// A key made for this code alone, as on the Server page.
  void _show(MacServerStatus s, String address) {
    final mac = ref.read(macServerClientProvider);
    final api = ref.read(apiClientProvider);
    Future<Uint8List> draw() async {
      if (s.password.isEmpty) return mac.qrCode(address);
      final made = await api.makeDeviceKey();
      return mac.qrCode(
          serverCodeText(address, made?.key ?? s.password, name: s.macName));
    }

    _shown?.cancel();
    setState(() {
      _shown = Timer(ConnectDevice.showFor, _hide);
      _qrFor = address;
      _qr = draw();
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(macServerProvider);
    final away = s?.awayAddress;
    final otherVpn = s?.networks.any((n) => n.vpn) ?? false;
    final mac = ref.read(macServerClientProvider);
    if (s == null || !s.isUp) {
      return const _Panel(title: 'Read away from home', children: [
        SizedBox(height: 6),
        _Words('Start the server first.'),
      ]);
    }
    if (away == null) {
      return _Panel(title: 'Read away from home', children: [
        const SizedBox(height: 6),
        const _Words('Only devices on your home network reach this Mac, which '
            'keeps strangers out. Tailscale is an app from another company '
            'that joins your own devices wherever they are. It is free for '
            'personal use.'),
        const _Numbered([
          'Install Tailscale on this Mac and sign in.',
          'Come back here. LCS sees it by itself and shows the scan code for '
              'your iPad.',
        ]),
        if (otherVpn) ...[
          const SizedBox(height: 10),
          const _Words('This Mac is on another VPN. If your iPad can join that '
              'one, pick VPN under Address instead.'),
        ],
        const SizedBox(height: 10),
        const _Words("Don't open a port in your router for LCS: then anyone on "
            'the internet can try your password.'),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: ShopButton('Get Tailscale',
              primary: true, onPressed: () => mac.openUrl(tailscaleUrl)),
        ),
      ]);
    }
    // Another address since: the code on screen is for the old one.
    final qr = _qrFor == away.url ? _qr : null;
    final sleep = ref.watch(macSleepProvider).value;
    final c = ShopColors.watch(ref, context);
    return _Panel(title: 'Read away from home', children: [
      const SizedBox(height: 6),
      const _Words('This Mac has Tailscale, so your iPad or iPhone can reach it '
          'from anywhere.'),
      const _Numbered([
        'Install Tailscale on your iPad from the App Store. Sign in with the '
            'account this Mac uses, and turn it on.',
        'In SpinRack, go to Servers, edit this server or add it, and tap Scan '
            'the code in LCS.',
        'Turn Wi-Fi off on an iPhone, or go out with your iPad, and open a '
            'comic.',
      ]),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Column(children: [
          CodeBox(
              qr: qr,
              label: 'QR code for away from home',
              onShow: () => _show(s, away.url),
              onRetry: () => _show(s, away.url),
              instead: 'Try again, or type the address in SpinRack.'),
          if (qr != null) ...[
            const SizedBox(height: 6),
            ShopButton('Hide Code', onPressed: _hide),
          ],
        ]),
        const SizedBox(width: 18),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Address away from home',
                style: TextStyle(fontSize: 12, color: c.t2)),
            const SizedBox(height: 1),
            SelectableText(away.url,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
            const SizedBox(height: 6),
            CopyButton(away.url),
            const SizedBox(height: 10),
            const _Words('It works at home too, while Tailscale is on. '
                '$oldSpinRackWarning'),
          ]),
        ),
      ]),
      const SizedBox(height: 14),
      const _Words("What LCS can't check", strong: true),
      const SizedBox(height: 2),
      const _Words('Whether Tailscale is on and signed in on your iPad, and '
          'whether your Tailscale rules let it reach this Mac. This Mac also '
          'has to stay awake and online.'),
      if (sleep != null && sleep.sleeps) ...[
        const SizedBox(height: 10),
        _Words('This Mac goes to sleep while plugged in. '
            '${stayAwakeAdvice(sleep)}'),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: ShopButton('Open Settings',
              onPressed: () => mac.openSettings(sleep.laptop
                  ? MacSettingsPane.battery
                  : MacSettingsPane.energy)),
        ),
      ],
    ]);
  }
}
