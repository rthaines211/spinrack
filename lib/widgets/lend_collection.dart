import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/server_url.dart';
import '../config/shop_colors.dart';
import '../models/collection.dart';
import '../models/lending.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/mac_server.dart';
import 'connect_device.dart';
import 'get_spinrack.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Lends [list] to a visitor for a week: a scan code that opens only this
/// collection, and who has it now, each with End Now.
Future<void> showLend(BuildContext context, Collection list) =>
    showShopPanel<void>(context, width: 480, child: LendCollection(list));

/// "Friday, January 8".
String _day(BuildContext context, DateTime at) {
  final l = MaterialLocalizations.of(context);
  // "Friday, January 8, 2027": a week ahead needs no year.
  return l.formatFullDate(at).replaceFirst(', ${at.year}', '');
}

class LendCollection extends ConsumerStatefulWidget {
  final Collection list;
  const LendCollection(this.list, {super.key});

  @override
  ConsumerState<LendCollection> createState() => _LendCollectionState();
}

class _LendCollectionState extends ConsumerState<LendCollection> {
  /// What is lent of this collection, null until LCS has said so.
  List<Lending>? _lent;

  /// The code that was made here and no device has used yet. It is kept while
  /// the panel is open, so Show Code again shows the same one.
  ({String id, String key, DateTime endsAt})? _made;
  Future<Uint8List>? _qr;

  /// Running while the code is on screen.
  Timer? _shown;
  bool _tooOld = false;

  /// Who scanned the code that was just up.
  Lending? _in;
  final _ending = <String>{};
  String? _failed;

  late final Timer _asking;

  @override
  void initState() {
    super.initState();
    _asking = Timer.periodic(ConnectDevice.askEvery, (_) => _ask());
    _ask();
  }

  @override
  void dispose() {
    _asking.cancel();
    _shown?.cancel();
    super.dispose();
  }

  Future<void> _ask() async {
    final asked = _made;
    final List<Lending> all;
    try {
      all = await ref.read(apiClientProvider).fetchLendings();
    } catch (e) {
      debugPrint('what is lent failed: $e'); // asked again in a moment
      return;
    }
    if (!mounted) return;
    setState(() {
      _lent = [
        for (final l in all)
          if (l.collectionId == widget.list.id && !_ending.contains(l.id)) l,
      ];
      final made = _made;
      // An answer from before the code was made doesn't know it.
      if (made == null || made != asked) return;
      final now = _lent!.where((l) => l.id == made.id).firstOrNull;
      if (now != null && !now.used) return;
      // A device has it, or nobody came in time: the code is no use any more.
      _in = now;
      _made = null;
      _hide();
    });
  }

  Future<Uint8List> _draw(String address, String name) async {
    var made = _made;
    if (made == null) {
      made = await ref.read(apiClientProvider).lend(widget.list.id);
      if (made == null) {
        if (mounted) setState(() => _tooOld = true);
        throw StateError('this LCS cannot lend');
      }
      _made = made;
      unawaited(_ask());
    }
    return ref
        .read(macServerClientProvider)
        .qrCode(serverCodeText(address, made.key, name: name));
  }

  void _show(MacServerStatus s, String address) => setState(() {
        _in = null;
        // The box shows what went wrong, unless it has made way for a line.
        _qr = _draw(address, s.macName)..ignore();
        _shown?.cancel();
        _shown = Timer(ConnectDevice.showFor, () => setState(_hide));
      });

  void _hide() {
    _shown?.cancel();
    _shown = null;
    _qr = null;
  }

  Future<void> _end(Lending l) async {
    setState(() {
      _ending.add(l.id);
      _failed = null;
    });
    String? failed;
    try {
      await ref.read(apiClientProvider).endLending(l.id);
    } catch (_) {
      failed = "Couldn't end it. The visitor can still read. Check that the "
          'server is running, then try again.';
    }
    if (!mounted) return;
    setState(() {
      _failed = failed;
      if (failed != null) {
        _ending.remove(l.id);
        return;
      }
      _lent = [...?_lent?.where((o) => o.id != l.id)];
      if (_in?.id == l.id) _in = null;
      if (_made?.id == l.id) {
        _made = null;
        _hide();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final s = ref.watch(macServerProvider);
    final address = s?.address?.url;
    final plain = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    final strong =
        TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.tx);
    final lent = _lent ?? const <Lending>[];

    final String? cannot = switch (s) {
      _ when _tooOld =>
        'This LCS is too old to lend. Update it, then try again.',
      _ when widget.list.seriesIds.isEmpty =>
        'This collection is empty. Drag a series onto it first.',
      null => 'Start the server first.',
      _ when !s.isUp => 'Start the server first.',
      _ when address == null =>
        "This Mac isn't on a network right now. Connect it to Wi-Fi first.",
      _ when s.password.isEmpty =>
        'LCS needs its password to lend. Set one in Settings first.',
      _ => null,
    };

    Widget step(String n, String title, String line) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 18, child: Text(n, style: strong)),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: strong),
                    Text(line, style: plain),
                  ]),
            ),
          ]),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading('Lend “${widget.list.name}” for a week', size: 20),
          const SizedBox(height: 6),
          Text(
              'A visitor reads this collection in their own SpinRack and sees '
              'nothing else of yours. It ends by itself.',
              style: plain),
          const SizedBox(height: 16),
          if (cannot != null)
            Semantics(liveRegion: true, child: Text(cannot, style: strong))
          else
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Column(children: [
                CodeBox(
                    qr: _qr,
                    label: 'QR code to lend ${widget.list.name}',
                    onShow: () => _show(s!, address!),
                    onRetry: () => _show(s!, address!),
                    instead: 'Check that the server is running.'),
                if (_qr != null) ...[
                  const SizedBox(height: 6),
                  ShopButton('Hide Code', onPressed: () => setState(_hide)),
                ],
              ]),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      step('1', 'Same Wi-Fi',
                          'Their iPad or iPhone has to be on your network.'),
                      step('2', 'Scan this code',
                          'In SpinRack 1.2 or newer: Add server, then scan.'),
                      step('3', 'One device for each code',
                          'It has to be scanned within 15 minutes.'),
                    ]),
              ),
            ]),
          if (_in case final now?) ...[
            const SizedBox(height: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                  '${now.device.isEmpty ? 'The device' : now.device} is in, '
                  'until ${_day(context, now.endsAt)}.',
                  style: strong),
            ),
          ],
          if (lent.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: c.hair),
            const SizedBox(height: 10),
            for (final l in lent)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              !l.used
                                  ? 'Not scanned yet'
                                  : l.device.isEmpty
                                      ? 'A device'
                                      : l.device,
                              style: strong),
                          Text(
                              l.used || l.useBy == null
                                  ? 'Ends ${_day(context, l.endsAt)}'
                                  : 'The code works until '
                                      '${TimeOfDay.fromDateTime(l.useBy!).format(context)}',
                              style: plain),
                        ]),
                  ),
                  const SizedBox(width: 12),
                  Semantics(
                    label: 'End now: ${l.device.isEmpty ? 'a code' : l.device}',
                    button: true,
                    excludeSemantics: true,
                    onTap: _ending.contains(l.id) ? null : () => _end(l),
                    child: ShopButton('End Now',
                        onPressed:
                            _ending.contains(l.id) ? null : () => _end(l)),
                  ),
                ]),
              ),
          ],
          if (_failed case final failed?) ...[
            const SizedBox(height: 6),
            Semantics(liveRegion: true, child: Text(failed, style: strong)),
          ],
          const SizedBox(height: 12),
          Text(
              'What they download stays on their device. SpinRack is free with '
              'one server; a visitor who already has one needs SpinRack Pro to '
              'add yours.',
              style: TextStyle(fontSize: 12, height: 1.4, color: c.t2)),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
