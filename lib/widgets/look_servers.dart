import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../config/scheme.dart';
import '../models/server_source.dart';
import '../providers/accent_provider.dart';
import '../providers/cache_providers.dart';
import '../providers/connectivity_provider.dart';
import '../providers/mirror_provider.dart';
import '../providers/providers.dart';
import '../providers/source_provider.dart';
import '../config/cloud_keys.dart';
import '../screens/cloud_screens.dart';
import '../services/cloud/cloud_drive.dart' show CloudFolder;
import 'cloud_button.dart';
import 'network_drive_button.dart';
import 'local_import_button.dart';
import 'look_controls.dart';
import 'look_library.dart' show lookMargin;
import 'look_motion.dart';
import 'look_shelf.dart';
import 'look_stats.dart' show LookPageHead;
import 'pro_sheet.dart' show ProTag;

/// Whether a saved server that isn't in use answers, asked once when the page
/// opens. The one in use has [connectivityProvider].
final serverAnswersProvider =
    FutureProvider.autoDispose.family<bool, String>((ref, id) async {
  final source =
      ref.watch(sourceListProvider).where((s) => s.id == id).firstOrNull;
  if (source == null || source.type == SourceType.local) return true;
  return clientFor(source, deviceId: ref.read(serverConfigProvider).deviceId)
      .checkConnection();
});

/// Up to five covers of a source, from what is saved on the device: a server
/// that isn't in use, or can't be reached, still shows its shelf.
final serverShelfProvider =
    FutureProvider.autoDispose.family<List<File>, String>((ref, id) async {
  final docs = await ref.watch(docsDirProvider.future);
  final dir = Directory(p.join(docs, 'covers', id));
  final files = <File>[];
  try {
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.jpg')) files.add(f);
      // Enough to pick from; a big library has thousands.
      if (files.length == 60) break;
    }
  } catch (_) {} // no covers yet
  files.sort((a, b) => a.path.compareTo(b.path));
  // Spread over what was found, so a run of one series doesn't fill it.
  final step = files.length < 5 ? 1 : files.length ~/ 5;
  return [for (var i = 0; i < files.length && i ~/ step < 5; i += step) files[i]];
});

/// Look D's Servers: each one a shop window with its covers, and a sign that
/// says whether it's open. `ServersScreen` hands over to it, and keeps what
/// the buttons do.
class LookServersPage extends ConsumerWidget {
  final VoidCallback onAdd;
  final ValueChanged<ServerSource> onEdit, onSignOut;

  /// A cloud's: another folder as its library, and a new sign-in.
  final ValueChanged<ServerSource> onFolder, onSignIn;

  /// Comics on the device, for the source without a server.
  final int Function(ServerSource) comicCount;

  const LookServersPage(
      {super.key,
      required this.onAdd,
      required this.onEdit,
      required this.onSignOut,
      required this.onFolder,
      required this.onSignIn,
      required this.comicCount});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = ref.watch(activeSourceProvider);
    final sources = [
      for (final s in ref.watch(sourceListProvider))
        if (s.baseUrl.isNotEmpty) s,
    ]..sort((a, b) => (b.id == active.id ? 1 : 0) - (a.id == active.id ? 1 : 0));
    final margin = lookMargin(context);
    Widget card(ServerSource s, double height) => _ServerCard(
          s,
          active: s.id == active.id,
          height: height,
          comics: s.type == SourceType.local ? comicCount(s) : 0,
          onEdit: () => onEdit(s),
          onSignOut: () => onSignOut(s),
          onFolder: () => onFolder(s),
          onSignIn: () => onSignIn(s),
        );
    return Scaffold(
      backgroundColor: context.scheme.bg,
      body: ListView(
        padding:
            EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 28),
        children: [
          LookPageHead('Servers', actions: [
            if (hasServer(sources)) const ProTag(),
            LookIconButton(Icons.add_rounded,
                label: 'Add server', size: 28, onTap: onAdd),
          ]),
          Padding(
            padding: EdgeInsets.fromLTRB(margin, 6, margin, 0),
            child: LayoutBuilder(builder: (context, box) {
              final two = box.maxWidth >= 640 && sources.length > 2;
              final half = (box.maxWidth - 20) / 2;
              return Wrap(
                spacing: 20,
                runSpacing: 16,
                children: [
                  for (final (i, s) in sources.indexed)
                    SizedBox(
                      width: two && i > 0 ? half : box.maxWidth,
                      child: card(
                          s,
                          box.maxWidth < 640
                              ? 104
                              : i == 0
                                  ? 230
                                  : 150),
                    ),
                  if (cloudTypes.isNotEmpty)
                    SizedBox(width: box.maxWidth, child: const CloudButton()),
                  if (offersNetworkDrives)
                    SizedBox(
                        width: box.maxWidth,
                        child: const NetworkDriveButton()),
                  // Free, and next to any servers.
                  if (!isAndroid && !isMac)
                    SizedBox(
                        width: box.maxWidth,
                        child: const LocalImportButton(intoLocal: true)),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

enum _Sign { open, silent, checking, always }

class _ServerCard extends ConsumerWidget {
  final ServerSource source;
  final bool active;
  final double height;
  final int comics;
  final VoidCallback onEdit, onSignOut, onFolder, onSignIn;

  const _ServerCard(this.source,
      {required this.active,
      required this.height,
      required this.comics,
      required this.onEdit,
      required this.onSignOut,
      required this.onFolder,
      required this.onSignIn});

  bool get _cloud => source.type.isCloud;
  bool get _local => source.type == SourceType.local;
  String get _name =>
      _local ? 'On this ${LayoutBreakpoint.deviceNoun}' : source.name;

  void _use(WidgetRef ref) {
    HapticFeedback.selectionClick();
    ref.read(activeSourceIdProvider.notifier).select(source.id);
  }

  void _menu(BuildContext context) => showLookSheet<void>(
        context,
        (sheet) => LookSheet(
          title: _name,
          subtitle: _local
              ? null
              : _cloud
                  ? source.username
                  : _host,
          child: Column(children: [
            const LookRule(),
            // Nothing to edit on a source with no address or login.
            if (_cloud) ...[
              // The folders are the active source's.
              if (active)
                LookRow(
                    source.type.picksComics
                        ? 'Browse comics'
                        : 'Browse folders', icon: Icons.folder_open_rounded,
                    onTap: () {
                  Navigator.pop(sheet);
                  CloudBrowsePage.open(context);
                }),
              LookRow(
                  source.type.picksComics
                      ? 'Pick more comics'
                      : 'Choose another folder',
                  icon: source.type.picksComics
                      ? Icons.library_add_outlined
                      : Icons.drive_file_move_outline, onTap: () {
                Navigator.pop(sheet);
                onFolder();
              }),
              LookRow(
                  source.type == SourceType.networkDrive
                      ? 'Edit address or login'
                      : 'Sign in again',
                  icon: Icons.login_rounded, onTap: () {
                Navigator.pop(sheet);
                onSignIn();
              }),
            ] else if (!_local)
              LookRow('Edit address or login', icon: Icons.edit_outlined,
                  onTap: () {
                Navigator.pop(sheet);
                onEdit();
              }),
            LookRow(_local ? 'Remove' : 'Sign out',
                icon: _local
                    ? Icons.delete_outline_rounded
                    : Icons.logout_rounded, onTap: () {
              Navigator.pop(sheet);
              onSignOut();
            }),
          ]),
        ),
      );

  String get _host => Uri.tryParse(source.baseUrl)?.host ?? source.baseUrl;

  /// A cloud's library folder, by name.
  String get _folder {
    if (source.type.picksComics) return 'Comics you picked';
    final f = CloudFolder.decode(source.catalogPath);
    return f == null || f.isWhole ? 'Everything' : f.name;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final answer =
        active || _local ? null : ref.watch(serverAnswersProvider(source.id));
    final sign = _local
        ? _Sign.always
        : answer == null
            ? ref.watch(connectivityProvider)
                ? _Sign.open
                : _Sign.silent
            : answer.isLoading
                ? _Sign.checking
                : answer.value ?? false
                    ? _Sign.open
                    : _Sign.silent;
    final covers =
        ref.watch(serverShelfProvider(source.id)).value ?? const <File>[];
    final series = active && !_local
        ? ref.watch(mirrorLibraryProvider).value?.length
        : null;
    final silent = sign == _Sign.silent;
    final about = _local
        ? comics == 1
            ? '1 comic you imported'
            : '$comics comics you imported'
        : [
            _cloud ? _folder : source.type.label,
            if (series != null)
              '$series series'
            else if (!_cloud)
              _host,
          ].join(', ');
    final fill = ref.watch(highlightProvider);
    final word = switch (sign) {
      _Sign.open => 'Open',
      _Sign.silent => 'No answer',
      _Sign.checking => 'Checking',
      _Sign.always => 'Always open',
    };
    final large = MediaQuery.textScalerOf(context).scale(10) > 13.5;
    void retry() => active
        ? ref.read(connectivityProvider.notifier).check()
        : ref.invalidate(serverAnswersProvider(source.id));
    final button = silent
        ? LookPlainButton('Try again', onTap: retry)
        : active
            ? null
            : LookPlainButton('Use', onTap: () => _use(ref));
    return Container(
      foregroundDecoration:
          BoxDecoration(border: Border.all(color: s.ink, width: 3)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            children: [
              if (covers.isEmpty)
                Padding(
                    padding: const EdgeInsets.all(14),
                    child: LookBlank(5, height: height - 28))
              else
                LookShelf(
                  height: height,
                  faded: silent || sign == _Sign.checking,
                  weights: [for (final _ in covers) 1],
                  pictures: [
                    for (final f in covers) LookPicture('', file: f),
                  ],
                ),
              Positioned(
                right: 18,
                top: 0,
                bottom: 0,
                child: Center(
                  // The sign is turned over when the answer comes.
                  child: LookPop(
                    child: KeyedSubtree(
                      key: ValueKey(sign),
                      child: switch (sign) {
                        _Sign.open => LookSign(word,
                            fill: fill, color: Scheme.onAccent(fill), size: 26),
                        _Sign.silent => LookSign(word,
                            fill: LookSign.red, color: Colors.white, size: 26),
                        _ => LookSign(word, size: 26),
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
          ColoredBox(color: s.ink, child: const SizedBox(height: 3)),
          Padding(
            padding: const EdgeInsets.fromLTRB(15, 9, 7, 9),
            child: Row(children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_name,
                        style: TextStyle(
                            fontSize: 18.5,
                            height: 1.25,
                            fontWeight: FontWeight.w700,
                            color: s.tx)),
                    Text(active ? '$about. In use now.' : about,
                        style: TextStyle(
                            fontSize: 15, height: 1.3, color: s.t2)),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (!large) ?button,
              LookIconButton(Icons.more_horiz_rounded,
                  label: 'More about $_name', onTap: () => _menu(context)),
            ]),
          ),
          // Large text needs the whole line for the name.
          if (large && button != null)
            Padding(
                padding: const EdgeInsets.fromLTRB(15, 0, 15, 13),
                child: button),
        ],
      ),
    );
  }
}
