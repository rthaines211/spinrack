import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../config/layout_breakpoint.dart';
import '../config/scheme.dart';
import '../config/string_utils.dart';
import '../providers/local_import_provider.dart';
import '../services/comic_files.dart' show FetchProblem;
import 'look_controls.dart';
import 'look_help.dart';

enum ImportFrom { files, folder }

/// Asks what to import from Files, and says how to find a cloud there: the
/// picker shows Dropbox, Google Drive and OneDrive only once each is turned on.
/// [look]: in look D, here and below. [leaves]: the Library shows a server
/// now, and these go to the device's own comics instead.
Future<ImportFrom?> showImportSheet(BuildContext context,
        {bool look = false, bool leaves = false}) =>
    look
        ? showLookSheet<ImportFrom>(
            context, (_) => ImportSheet(look: true, leaves: leaves))
        : showModalBottomSheet<ImportFrom>(
            context: context,
            isScrollControlled: true,
            backgroundColor: context.scheme.s1,
            builder: (_) => const ImportSheet(),
          );

class ImportSheet extends StatelessWidget {
  final bool look;
  final bool leaves;
  const ImportSheet({super.key, this.look = false, this.leaves = false});

  static const _files = 'One or more CBZ, CBR, PDF or ePUB files.';
  static const _folder = 'Copies every comic in it, and in the folders inside '
      "it, once. Comics you add to it later don't come along. Google Drive and "
      'OneDrive may only let you choose comics.';

  @override
  Widget build(BuildContext context) {
    final from = 'From this ${LayoutBreakpoint.deviceNoun}, iCloud Drive, '
        'Dropbox, Google Drive or OneDrive.';
    return look ? _look(context, from) : _plain(context, from);
  }

  Widget _look(BuildContext context, String from) => LookSheet(
        title: 'Import comics',
        subtitle: from,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (leaves) ...[
              const SizedBox(height: 8),
              Text(
                  'They stay on this ${LayoutBreakpoint.deviceNoun}, apart '
                  'from your server, and the Library switches to them. '
                  // An iPad has no More: Settings is on its rail.
                  'To go back, open '
                  '${LayoutBreakpoint.isTablet(context) ? 'Settings' : 'More'}, '
                  'then Servers.',
                  style: TextStyle(
                      fontSize: 15.5, height: 1.35, color: context.scheme.tx)),
            ],
            const SizedBox(height: 8),
            LookChoice('Choose comics',
                line: _files,
                main: true,
                onTap: () => Navigator.pop(context, ImportFrom.files)),
            const SizedBox(height: 10),
            LookChoice('Import a whole folder',
                line: _folder,
                onTap: () => Navigator.pop(context, ImportFrom.folder)),
            const SizedBox(height: 6),
            _help(context, 0),
          ],
        ),
      );

  Widget _plain(BuildContext context, String from) {
    final scheme = context.scheme;
    ListTile choice(ImportFrom from, IconData icon, String title, String text) =>
        ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          leading: Icon(icon, color: scheme.tx),
          title: Text(title, style: TextStyle(color: scheme.tx)),
          subtitle: Text(text, style: TextStyle(color: scheme.t2)),
          onTap: () => Navigator.pop(context, from),
        );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('Import comics',
                  style: AppTheme.titleMedium.copyWith(color: scheme.tx)),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(from, style: TextStyle(color: scheme.t2)),
            ),
            const SizedBox(height: 8),
            choice(ImportFrom.files, Icons.auto_stories_outlined,
                'Choose comics', _files),
            choice(ImportFrom.folder, Icons.folder_outlined, 'Import a whole folder',
                _folder),
            _help(context, 20),
          ],
        ),
      ),
    );
  }

  Widget _help(BuildContext context, double inset) {
    final scheme = context.scheme;
    return Theme(
      // No lines around the open tile.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.symmetric(horizontal: inset),
        childrenPadding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
        expandedAlignment: Alignment.centerLeft,
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: scheme.t2,
        collapsedIconColor: scheme.t2,
        title: Text("Don't see your cloud in Files?",
            style: TextStyle(fontSize: 15, color: scheme.t2)),
        children: [
          for (final step in const [
            '1. Install its app and sign in.',
            '2. Open the Files app, then Browse.',
            '3. Tap the More button (three dots), then Edit.',
            '4. Turn your cloud on and tap Done.',
            'Dropbox stays hidden while its app has a passcode.',
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(step, style: TextStyle(color: scheme.t2)),
            ),
        ],
      ),
    );
  }
}

String comicCount(int n) => '$n ${n == 1 ? 'comic' : 'comics'}';

/// "Import 40 comics?" for a picked folder, or that they don't fit.
Future<bool> confirmFolderImport(
    BuildContext context, FolderImport folder,
    {bool look = false}) async {
  final device = LayoutBreakpoint.deviceNoun;
  final (:comics, :alreadyHere, :bytes, :freeBytes, :unread) = folder;
  final fits = bytes == null || freeBytes == null || bytes < freeBytes;
  final lines = fits
      ? [
          '${bytes == null ? '' : 'About ${formatBytes(bytes)}. '}'
              'They are copied to this $device. Keep SpinRack open until '
              "it's done.",
          if (alreadyHere > 0)
            '${comicCount(alreadyHere)} in this folder '
                '${alreadyHere == 1 ? 'is' : 'are'} already here.',
          if (unread.isNotEmpty) unreadFolders(unread),
        ]
      : [
          'They need about ${formatBytes(bytes)}, and this $device has '
              '${formatBytes(freeBytes)} free. Choose a smaller folder, or '
              'free up some space.',
        ];
  if (!fits) {
    await _tell(context, look, 'No room for ${comicCount(comics)}', lines);
    return false;
  }
  return _ask(context, look, 'Import ${comicCount(comics)}?', lines,
      yes: 'Import', no: 'Cancel');
}

/// Says what came of a pick: a snackbar when all of it went well, else a
/// dialog with what didn't. [context] is the navigator's, and gone (null) when
/// the app has moved on.
void showImportReport(ImportReport report, ScaffoldMessengerState messenger,
    BuildContext? context,
    {bool look = false, SnackBarAction? action}) {
  final failed = report.outcomes.where((o) => o.problem != null).toList();
  final ended = switch (report.ended) {
    null || FetchProblem.stopped => null,
    FetchProblem.network => "Lost the connection to your cloud.",
    FetchProblem.signIn => "Your cloud's app is signed out. Open it and sign in.",
    _ => 'This ${LayoutBreakpoint.deviceNoun} is full.',
  };
  final lines = [
    for (final f in failed) '${f.fileName}: ${f.problem}',
    if (ended != null)
      "$ended ${comicCount(report.notTried)} "
          "${report.notTried == 1 ? 'is' : 'are'} left. Import again to get "
          "${report.notTried == 1 ? 'it' : 'the rest'}.",
    if (report.unread.isNotEmpty) unreadFolders(report.unread),
  ];
  final n = report.imported;
  if (lines.isEmpty) {
    final here = report.alreadyHere;
    messenger.showSnackBar(SnackBar(
        action: n > 0 ? action : null,
        persist: false,
        duration: Duration(seconds: n > 0 && action != null ? 8 : 4),
        content: Text(report.ended == FetchProblem.stopped
            ? 'Stopped. Imported ${comicCount(n)}'
            : report.outcomes.isNotEmpty
                ? 'Imported ${comicCount(n)}'
                    '${here > 0 ? '. $here ${here == 1 ? 'was' : 'were'} already here' : ''}'
                : here > 0
                    ? 'Nothing new: ${comicCount(here)} already here'
                    : 'No comics in that folder')));
    return;
  }
  if (context == null) return;
  final tried = report.outcomes.length + report.notTried;
  _tell(
      context,
      look,
      look && n == 0 && failed.length == 1 && tried == 1
          ? "Couldn't add this comic"
          : 'Imported $n of $tried',
      lines,
      help: failed.isNotEmpty);
}

/// Offers to end a running import.
Future<bool> confirmStopImport(BuildContext context, {bool look = false}) =>
    _ask(context, look, 'Stop importing?',
        const ['The comics imported so far stay.'],
        yes: 'Stop', no: 'Keep going');

Future<bool> _ask(
        BuildContext context, bool look, String title, List<String> lines,
        {required String yes, required String no}) async =>
    look
        ? await confirmLook(context,
            title: title, body: lines.join('\n\n'), action: yes, cancel: no)
        : await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                backgroundColor: ctx.scheme.s1,
                title: Text(title),
                content: SingleChildScrollView(child: _Lines(lines)),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: Text(no)),
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: Text(yes)),
                ],
              ),
            ) ??
            false;

Future<void> _tell(
        BuildContext context, bool look, String title, List<String> lines,
        {bool help = false}) =>
    look
        ? showLookSheet<void>(
            context,
            (sheet) => LookSheet(
                title: title,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Lines(lines),
                    if (help) ...[
                      const SizedBox(height: 10),
                      LookPlainButton('What SpinRack can open', onTap: () {
                        Navigator.pop(sheet);
                        showAddComicsGuide(context);
                      }),
                    ],
                  ],
                )))
        : showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              backgroundColor: ctx.scheme.s1,
              title: Text(title),
              content: SingleChildScrollView(child: _Lines(lines)),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('OK')),
              ],
            ),
          );

String unreadFolders(List<String> folders) =>
    "Couldn't open ${folders.length == 1 ? 'the folder' : 'these folders'}: "
    '${folders.join(', ')}.';

class _Lines extends StatelessWidget {
  final List<String> lines;
  const _Lines(this.lines);

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(line),
            ),
        ],
      );
}
