import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import 'copy_button.dart';
import 'shop_parts.dart';

/// The provider token in App Store Connect's campaign links: the number after
/// `pt=`, the same in every link of this developer. Not a secret. Apple counts
/// a campaign only with it.
const appStoreProviderToken = '129074378';

/// Names LCS in App Store Connect's campaigns (Analytics → Acquisition).
const lcsCampaign = 'lcs-mac';

/// SpinRack's App Store page, in the reader's own country's store, marked as
/// coming from LCS so its installs can be counted. The one place that does.
const spinRackStoreUrl = 'https://apps.apple.com/app/id6831270255?'
    'pt=$appStoreProviderToken&ct=$lcsCampaign&mt=8';

/// What the SpinRack *in the App Store* runs on, which isn't always what this
/// code builds for (`test/ios_minimum_test.dart`). The one place LCS says it:
/// '17' from the LCS that ships after SpinRack 1.3 is in the store.
const spinRackMinimumOS = '26';
const spinRackNeeds =
    'Needs iPadOS $spinRackMinimumOS or iOS $spinRackMinimumOS, or later.';

/// Why to get it, in three lines. Keep them true to the store's own text: what
/// is free, and what isn't.
const spinRackReasons = [
  (
    Icons.auto_stories_rounded,
    'Free to read',
    'Every comic on this Mac. Pro is an optional one-time purchase.'
  ),
  (
    Icons.bookmark_rounded,
    'Keeps your page',
    'Start on your iPad, continue on your iPhone.'
  ),
  (Icons.lock_rounded, 'Private', 'No account, no ads, no tracking.'),
];

/// SpinRack for someone who doesn't have it: what it looks like, why, what it
/// needs and the App Store's code. The code isn't a secret, so it's just there.
class GetSpinRack extends ConsumerStatefulWidget {
  final VoidCallback onBack;

  /// The button that goes on to the server's own code.
  final String back;

  /// They have it, in a version from before it could scan LCS's code.
  final bool update;
  const GetSpinRack(
      {super.key,
      required this.onBack,
      this.back = 'Back to My Code',
      this.update = false});

  @override
  ConsumerState<GetSpinRack> createState() => _GetSpinRackState();
}

class _GetSpinRackState extends ConsumerState<GetSpinRack> {
  late Future<Uint8List> _qr = _draw();
  Future<Uint8List> _draw() =>
      ref.read(macServerClientProvider).qrCode(spinRackStoreUrl);

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    TextStyle strong(double size) =>
        TextStyle(fontSize: size, fontWeight: FontWeight.w600, color: c.tx);
    final small = TextStyle(fontSize: 12, height: 1.35, color: c.t2);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!widget.update) ...[
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Drawn by SpinRack's own Read page, with the sample comic's cover.
        Container(
          width: CodeBox.size,
          height: CodeBox.size * 4 / 3,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(8)),
          foregroundDecoration: BoxDecoration(
              border: Border.all(color: c.t2, width: 2),
              borderRadius: BorderRadius.circular(8)),
          child: Image.asset('assets/lcs/spinrack-read.jpg',
              fit: BoxFit.cover,
              semanticLabel: 'SpinRack on an iPad, with a comic to go on with'),
        ),
        const SizedBox(width: 18),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final (icon, title, line) in spinRackReasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 18, color: c.accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: strong(13)),
                              const SizedBox(height: 1),
                              Text(line, style: small),
                            ]),
                      ),
                    ]),
              ),
          ]),
        ),
      ]),
      const SizedBox(height: 16),
      ],
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CodeBox(
            qr: _qr,
            onShow: () {},
            onRetry: () => setState(() => _qr = _draw()),
            instead: 'Try again, or send yourself the link.',
            label: 'QR code for SpinRack in the App Store'),
        const SizedBox(width: 18),
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
                widget.update
                    ? 'Update SpinRack on your device'
                    : 'Get SpinRack on your iPad or iPhone',
                style: strong(13)),
            const SizedBox(height: 4),
            Text(
                widget.update
                    ? 'Point its camera at this code and tap Update in the App '
                        'Store. Then come back here.'
                    : 'Point its camera at this code, then come back here.',
                style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
            const SizedBox(height: 4),
            Text(spinRackNeeds, style: small),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              ShopButton(widget.back, onPressed: widget.onBack, primary: true),
              const CopyButton(spinRackStoreUrl, label: 'Copy Link'),
              // The Mac's own menu: Messages, AirDrop, Mail, Notes.
              Builder(
                builder: (button) => ShopButton('Share…', onPressed: () {
                  final box = button.findRenderObject()! as RenderBox;
                  ref.read(macServerClientProvider).share(spinRackStoreUrl,
                      box.localToGlobal(Offset.zero) & box.size);
                }),
              ),
            ]),
          ]),
        ),
      ]),
    ]);
  }
}

/// The QR code, or, while [qr] is null, its place with Show Code in it.
class CodeBox extends ConsumerWidget {
  static const size = 156.0;
  final Future<Uint8List>? qr;
  final VoidCallback onShow;
  final String label;
  final double side;

  /// A click on the code, to show it larger.
  final VoidCallback? onLarger;

  /// When it can't be drawn: tries again, and [instead] says what else works.
  final VoidCallback? onRetry;
  final String instead;
  const CodeBox(
      {super.key,
      required this.qr,
      required this.onShow,
      this.side = size,
      this.onLarger,
      this.onRetry,
      this.instead = '',
      this.label = 'QR code to connect a device'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final qr = this.qr;
    if (qr == null) {
      return _place(
          c,
          Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.qr_code_2_rounded, size: 48, color: c.t2),
            const SizedBox(height: 10),
            ShopButton('Show Code', onPressed: onShow, primary: true),
          ]));
    }
    Widget failed() => _place(
            c,
            // Smaller rather than cut off, with larger text.
            FittedBox(
                fit: BoxFit.scaleDown,
                child: SizedBox(
                    width: side - 18,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text("Couldn't draw the code.",
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600, color: c.tx)),
              const SizedBox(height: 4),
              Text(instead,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: c.t2)),
              if (onRetry != null) ...[
                const SizedBox(height: 8),
                ShopButton('Try Again', onPressed: onRetry),
              ],
            ]))));
    return FutureBuilder<Uint8List>(
      // A new try starts empty, not with the last one's error.
      key: ObjectKey(qr),
      future: qr,
      builder: (_, snap) {
        if (snap.hasError) return failed();
        final code = Container(
          width: side,
          height: side,
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
              color: Colors.white, borderRadius: BorderRadius.circular(6)),
          child: snap.hasData
              ? Image.memory(snap.data!,
                  filterQuality: FilterQuality.none,
                  gaplessPlayback: true,
                  fit: BoxFit.contain,
                  semanticLabel: label)
              : null,
        );
        if (onLarger == null || !snap.hasData) return code;
        return Tooltip(
          message: 'Show it larger',
          excludeFromSemantics: true,
          child: Semantics(
            button: true,
            label: 'Show it larger',
            child: InkWell(
                onTap: onLarger,
                borderRadius: BorderRadius.circular(6),
                child: code),
          ),
        );
      },
    );
  }

  Widget _place(ShopColors c, Widget child) => Container(
        width: side,
        height: side,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: c.well,
          border: Border.all(color: c.hair),
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      );
}
