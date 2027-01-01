import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flavor.dart';
import '../config/shop_colors.dart';
import '../config/sort_title.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// The licenses of everything LCS is built from, in its own look: names on the
/// left, the words of the picked one on the right.
Future<void> showMacLicenses(BuildContext context) => showShopPanel<void>(
    context,
    width: 760,
    child: const SizedBox(height: 560, child: _Licenses()));

class _Licenses extends ConsumerStatefulWidget {
  const _Licenses();

  @override
  ConsumerState<_Licenses> createState() => _LicensesState();
}

class _LicensesState extends ConsumerState<_Licenses> {
  final _found = <String, List<LicenseEntry>>{};
  var _names = <String>[];
  String? _picked;
  bool _done = false;
  late final StreamSubscription<LicenseEntry> _reading;
  final _words = ScrollController();

  @override
  void initState() {
    super.initState();
    // Thousands of entries arrive one by one: shown once they're all there.
    _reading = LicenseRegistry.licenses.listen(
      (entry) {
        for (final name in entry.packages) {
          (_found[name] ??= []).add(entry);
        }
      },
      // One list that can't be read must not hide the others.
      onError: (Object e) => debugPrint('licenses: $e'),
      onDone: () => setState(() {
        _names = _found.keys.toList()..sort(compareTitles);
        _picked = _names.firstOrNull;
        _done = true;
      }),
    );
  }

  @override
  void dispose() {
    _reading.cancel();
    _words.dispose();
    super.dispose();
  }

  void _pick(String name) {
    setState(() => _picked = name);
    if (_words.hasClients) _words.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return Material(
      color: c.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 16, 14),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ShopHeading('Licenses'),
                    const SizedBox(height: 4),
                    Text(
                        !_done
                            ? 'Reading the list…'
                            : '$appName is built with these '
                                '${_names.length} pieces of open software. '
                                'Thank you to everyone who made them.',
                        style: TextStyle(fontSize: 13, color: c.t2)),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ShopButton('Close', onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Divider(height: 1, color: c.hair),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 230,
                  child: ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemExtent: grown(context, 28),
                    itemCount: _names.length,
                    itemBuilder: (_, i) => _row(c, _names[i]),
                  ),
                ),
                VerticalDivider(width: 1, color: c.hair),
                Expanded(child: _text(c)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(ShopColors c, String name) {
    final on = name == _picked;
    return Semantics(
      selected: on,
      child: Material(
        color: on ? c.accent : Colors.transparent,
        borderRadius: BorderRadius.circular(6),
        child: InkWell(
          borderRadius: BorderRadius.circular(6),
          focusColor: c.accent.withValues(alpha: 0.25),
          onTap: () => _pick(name),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: on ? FontWeight.w600 : null,
                      color: on ? c.onAccent : c.tx)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _text(ShopColors c) {
    final name = _picked;
    if (name == null) return const SizedBox.shrink();
    final lines = <Widget Function()>[
      () => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ShopHeading(name, size: 15)),
      for (final (i, entry) in _found[name]!.indexed) ...[
        if (i > 0) () => Divider(height: 32, color: c.hair),
        for (final p in entry.paragraphs)
          () {
            final centred = p.indent == LicenseParagraph.centeredIndent;
            return Padding(
              padding: EdgeInsets.only(
                  bottom: 10, left: centred ? 0 : 14.0 * p.indent),
              child: Text(p.text,
                  textAlign: centred ? TextAlign.center : null,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      fontWeight: centred ? FontWeight.w600 : null,
                      color: c.tx)),
            );
          },
      ],
    ];
    return SelectionArea(
      child: Scrollbar(
        controller: _words,
        child: ListView.builder(
          controller: _words,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          itemCount: lines.length,
          itemBuilder: (_, i) => lines[i](),
        ),
      ),
    );
  }
}
