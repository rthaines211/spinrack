import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import 'shop_parts.dart';
import 'spinrack_mark.dart';

/// Where anyone with a (free) ComicVine account sees their API key.
const comicVineKeyUrl = 'https://comicvine.gamespot.com/api/';

/// One step of a [DrawnSteps]: a small [picture], what to do, and a quieter
/// line about it.
class DrawnStep {
  final Widget picture;
  final String text;
  final String? more;
  const DrawnStep(this.picture, this.text, [this.more]);
}

/// Numbered steps side by side, each under a small picture, equally wide. No
/// LayoutBuilder in here: the Server page's cards ask for their height first.
class DrawnSteps extends ConsumerWidget {
  final List<DrawnStep> steps;
  const DrawnSteps(this.steps, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (i, s) in steps.indexed) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: MergeSemantics(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Container(
                      height: 64,
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 7),
                      decoration: BoxDecoration(
                          color: c.card,
                          border: Border.all(color: c.hair),
                          borderRadius: BorderRadius.circular(8)),
                      child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown, child: s.picture)),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text('${i + 1}. ${s.text}',
                      style: TextStyle(
                          fontSize: 13,
                          height: 1.3,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                  if (s.more case final more?)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(more,
                          style: TextStyle(
                              fontSize: 12, height: 1.3, color: c.t2)),
                    ),
                ]),
          ),
        ),
      ],
    ]);
  }
}

/// How to use the scan code, with SpinRack's own buttons, and what to do in one
/// from before it could scan ([onUpdate]).
class ScanSteps extends ConsumerWidget {
  final VoidCallback onUpdate;
  const ScanSteps({super.key, required this.onUpdate});

  /// The button in SpinRack, word for word.
  static const button = 'Scan the code in LCS';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DrawnSteps([
        DrawnStep(SpinRackMark.icon(size: 48), 'Open SpinRack',
            'On your iPad or iPhone.'),
        DrawnStep(_Kinds(), 'Pick LCS',
            'A server is there already? Tap Add server first.'),
        DrawnStep(_ScanButton(), 'Tap $button',
            "Then point it at the code. The Camera app can't do this."),
      ]),
      const SizedBox(height: 9),
      Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('No such button? Your SpinRack is older than 1.2.',
              style: TextStyle(fontSize: 12, height: 1.35, color: c.t2)),
          ShopLink('Update SpinRack', onTap: onUpdate),
        ],
      ),
    ]);
  }
}

/// Black on white, as SpinRack draws its buttons, in both of LCS's themes.
const _ink = Color(0xFF16130F), _paper = Color(0xFFFFFFFF);

Widget _word(String text, {Color color = _ink}) => Text(text,
    textScaler: TextScaler.noScaling,
    maxLines: 1,
    softWrap: false,
    style: TextStyle(
        fontSize: 12, height: 1.2, fontWeight: FontWeight.w700, color: color));

/// SpinRack's kinds of server, with LCS picked.
class _Kinds extends StatelessWidget {
  const _Kinds();

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(
            color: _paper, border: Border.all(color: _ink, width: 2)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Padding(
              padding: const EdgeInsets.symmetric(horizontal: 9),
              child: _word('OPDS')),
          Container(
              color: _ink,
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              child: _word('LCS', color: _paper)),
        ]),
      );
}

class _ScanButton extends StatelessWidget {
  const _ScanButton();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
            color: _paper, border: Border.all(color: _ink, width: 2)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.qr_code_scanner_rounded, size: 17, color: _ink),
          const SizedBox(width: 6),
          _word(ScanSteps.button),
        ]),
      );
}

/// Where the ComicVine key comes from, the same in setup, Settings and
/// matching. The form's own [field] goes under it.
class VineKeySteps extends ConsumerWidget {
  final Widget field;
  const VineKeySteps({super.key, required this.field});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const DrawnSteps([
          DrawnStep(_Page(account: true), 'Sign in to ComicVine',
              "Or make an account there. It's free."),
          DrawnStep(_Page(account: false), 'Copy your code',
              "It's long. ComicVine calls it your API key."),
          DrawnStep(_Paste(), 'Paste it below', 'LCS checks that it works.'),
        ]),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ShopButton('Open ComicVine',
              onPressed: () =>
                  ref.read(macServerClientProvider).openUrl(comicVineKeyUrl)),
        ),
        const SizedBox(height: 12),
        field,
      ]);
}

/// A web page: someone signing in, or the line with the code on it.
class _Page extends ConsumerWidget {
  final bool account;
  const _Page({required this.account});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    Widget bar(double width) => Container(
        width: width,
        height: 4,
        margin: const EdgeInsets.only(bottom: 4),
        color: c.buttonBorder);
    return Container(
      width: 92,
      height: 50,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
          color: c.field,
          border: Border.all(color: c.buttonBorder, width: 1.5),
          borderRadius: BorderRadius.circular(5)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(height: 8, color: c.buttonBorder),
        Expanded(
          child: account
              ? Icon(Icons.account_circle_rounded, size: 30, color: c.accent)
              : Padding(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [bar(40), const _Code(), const SizedBox(height: 4)]),
                ),
        ),
      ]),
    );
  }
}

/// The start of a made-up code, marked.
class _Code extends ConsumerWidget {
  const _Code();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
      color: c.accent,
      child: Text('4f9c07b2e…',
          textScaler: TextScaler.noScaling,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
              fontSize: 9,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: c.onAccent)),
    );
  }
}

class _Paste extends ConsumerWidget {
  const _Paste();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        decoration: BoxDecoration(
            color: c.field,
            border: Border.all(color: c.accent, width: 2),
            borderRadius: BorderRadius.circular(5)),
        child: const _Code(),
      ),
      const SizedBox(width: 6),
      Icon(Icons.check_circle_rounded, size: 20, color: c.accent),
    ]);
  }
}
