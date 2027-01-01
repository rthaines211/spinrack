import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/shop_colors.dart';
import '../models/other_apps.dart';
import '../providers/mac_server_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import '../services/mac_server.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

bool _open = false;

/// What was read in YACReader or ComicRack, brought into LCS: a look first,
/// then Bring In, and Undo.
Future<void> openMacPlaces(BuildContext context) async {
  if (_open) return;
  _open = true;
  try {
    await showShopPanel<void>(context, width: 560, child: const MacPlaces());
  } finally {
    _open = false;
  }
}

/// An older LCS doesn't know the question; a newer one answers in a sentence.
String otherAppsError(Object e) =>
    e is ApiException && (e.statusCode == 405 || e.message.startsWith('404 page'))
        ? 'This needs a newer LCS.'
        : e is FileSystemException
            ? "LCS can't read that file. Copy it to your desktop and try again."
            : apiErrorText(e);

final broughtPlacesProvider = FutureProvider.autoDispose<BroughtPlaces>(
    (ref) => ref.watch(apiClientProvider).fetchBroughtPlaces());

String _comics(int n) => n == 1 ? '1 comic' : '$n comics';
String _places(int n) => n == 1 ? '1 place' : '$n places';

class MacPlaces extends ConsumerStatefulWidget {
  const MacPlaces({super.key});

  @override
  ConsumerState<MacPlaces> createState() => _MacPlacesState();
}

class _MacPlacesState extends ConsumerState<MacPlaces> {
  bool _busy = false;
  String? _said;
  PlacesFound? _found;

  /// Brought in just now.
  int? _done;

  Future<void> _do(String meanwhile, Future<void> Function(ApiClient) act) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _said = meanwhile;
    });
    try {
      await act(ref.read(apiClientProvider));
    } catch (e) {
      debugPrint('places: $e');
      _said = switch (e) {
        PlatformException(message: final m?) => m,
        _ => otherAppsError(e),
      };
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _choose() async {
    final path =
        await ref.read(macServerClientProvider).chooseFile(MacFileFor.places);
    if (path == null || !mounted) return;
    await _do('Reading it…', (api) async {
      // YACReader keeps its library out of sight in the folder of the comics.
      final file = await FileSystemEntity.isDirectory(path)
          ? p.join(path, '.yacreaderlibrary', 'library.ydb')
          : path;
      if (file != path && !await File(file).exists()) {
        _said = 'There is no YACReader library in “${p.basename(path)}”. '
            'Choose the folder you added to YACReader.';
        return;
      }
      _show(await api.readOtherPlaces(file: await File(file).readAsBytes()));
    });
  }

  void _show(PlacesFound found) {
    _found = found;
    _said = null;
  }

  Future<void> _readFolder(String folder) => _do('Reading it…',
      (api) async => _show(await api.readOtherPlaces(folder: folder)));

  Future<void> _bring() => _do('Bringing them in…', (api) async {
        final sync = ref.read(syncEngineProvider);
        try {
          final (:id, :brought) = await api.bringPlaces(_found!.id);
          _done = id;
          _said = '${_places(brought)} came in. Your iPad gets '
              '${brought == 1 ? 'it' : 'them'} at its next sync.';
        } finally {
          // What was shown is used up, or too old to use.
          _found = null;
        }
        ref.invalidate(broughtPlacesProvider);
        sync?.sync().ignore();
      });

  Future<void> _undo(int id) => _do('Undoing…', (api) async {
        final sync = ref.read(syncEngineProvider);
        final (:back, :left) = await api.unbringPlaces(id);
        _done = null;
        _said = [
          '${_places(back)} ${back == 1 ? 'is' : 'are'} as before.',
          if (left > 0) 'You read on in ${_comics(left)} since: left alone.',
        ].join(' ');
        ref.invalidate(broughtPlacesProvider);
        sync?.sync().ignore();
      });

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    final found = _found;
    final said = _said;
    return Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading(
              found == null ? 'Bring Places From Another App' : 'From ${found.app}',
              size: 20),
          const SizedBox(height: 10),
          if (said != null) ...[
            Semantics(
                liveRegion: true,
                child: Text(said, style: quiet.copyWith(color: c.tx))),
            const SizedBox(height: 12),
          ],
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: found == null
                    ? _start(c, quiet)
                    : _preview(c, quiet, found),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 10,
            runSpacing: 10,
            children: [
              if (found != null) ...[
                ShopButton('Back',
                    onPressed: _busy ? null : () => setState(() => _found = null)),
                if (found.count > 0)
                  ShopButton('Bring In ${_places(found.count)}',
                      primary: true, onPressed: _busy ? null : _bring),
              ] else ...[
                if (_done case final id?)
                  ShopButton('Undo', onPressed: _busy ? null : () => _undo(id)),
                ShopButton('Close', onPressed: () => Navigator.pop(context)),
              ],
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> _start(ShopColors c, TextStyle quiet) {
    final before = ref.watch(broughtPlacesProvider).value;
    final l = MaterialLocalizations.of(context);
    return [
      Text(
          'What you read in YACReader or ComicRack can come along: which comics '
          'are read, and the page you are on. First you see what will change. '
          'Your comics and the other app stay as they are.',
          style: quiet),
      const SizedBox(height: 14),
      for (final f in before?.folders ?? const <String>[])
        _row(
          'YACReader, “${p.basename(f)}”',
          f,
          ShopButton('Look', onPressed: _busy ? null : () => _readFolder(f)),
          c,
          quiet,
        ),
      _row(
        'A file from another app',
        'YACReader: the folder of your comics. ComicRack: ComicDb.xml, or a '
            'backup made with File, Backup Database.',
        ShopButton('Choose…', onPressed: _busy ? null : _choose),
        c,
        quiet,
      ),
      if (before != null && before.imports.isNotEmpty) ...[
        const SizedBox(height: 14),
        const ShopHeading('Brought in before', size: 15),
        for (final i in before.imports)
          _row(
            i.app,
            '${_places(i.comics)}, ${l.formatShortDate(i.at)}',
            i.undone
                ? Text('Undone', style: quiet)
                : ShopButton('Undo', onPressed: _busy ? null : () => _undo(i.id)),
            c,
            quiet,
          ),
      ],
    ];
  }

  Widget _row(
          String title, String line, Widget end, ShopColors c, TextStyle quiet) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: c.tx)),
                  Text(line, style: quiet.copyWith(fontSize: 12.5)),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Semantics(label: title, child: end),
        ]),
      );

  List<Widget> _preview(ShopColors c, TextStyle quiet, PlacesFound f) => [
        Text(
            [
              '${_comics(f.marked)} ${f.marked == 1 ? 'was' : 'were'} read or '
                  'begun there.',
              if (f.count == 0) 'Nothing in LCS would change.',
              if (f.keptNewer > 0)
                '${_comics(f.keptNewer)} ${f.keptNewer == 1 ? 'has' : 'have'} a '
                    'newer place in LCS, which stays.',
              if (f.keptAhead > 0)
                'In ${_comics(f.keptAhead)} you are as far or further in LCS.',
              if (f.hidden > 0)
                '${_comics(f.hidden)} of hidden series '
                    '${f.hidden == 1 ? 'comes' : 'come'} along, not named here.',
            ].join(' '),
            style: quiet),
        if (f.bring.isNotEmpty)
          _Names('Will change', [
            for (final b in f.bring) (b.title, b.line),
          ], open: true),
        if (f.notFound.isNotEmpty)
          _Names('Not in your library', [for (final n in f.notFound) (n, '')]),
        if (f.unclear.isNotEmpty)
          _Names('More than one comic it could be, left alone',
              [for (final n in f.unclear) (n, '')]),
      ];
}

/// A list that opens under its name, a few rows high.
class _Names extends ConsumerStatefulWidget {
  final String title;
  final List<(String, String)> rows;
  final bool open;
  const _Names(this.title, this.rows, {this.open = false});

  @override
  ConsumerState<_Names> createState() => _NamesState();
}

class _NamesState extends ConsumerState<_Names> {
  late bool _shown = widget.open;

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
              child: ShopHeading('${widget.title}, ${widget.rows.length}',
                  size: 15)),
          Semantics(
            label: widget.title,
            child: ShopButton(_shown ? 'Hide' : 'Show',
                onPressed: () => setState(() => _shown = !_shown)),
          ),
        ]),
        if (_shown)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 220),
            child: ListView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.only(top: 6),
              itemCount: widget.rows.length,
              itemBuilder: (_, i) {
                final (title, line) = widget.rows[i];
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: MergeSemantics(
                    child: Row(children: [
                      Expanded(
                          child: Text(title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: c.tx))),
                      if (line.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Text(line, style: TextStyle(fontSize: 12.5, color: c.t2)),
                      ],
                    ]),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
