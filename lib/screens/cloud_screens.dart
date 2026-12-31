import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/cloud_provider.dart';
import '../providers/server_actions.dart';
import '../providers/source_provider.dart';
import '../services/reading_order.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/local_import.dart' show compareNatural;
import '../widgets/cloud_button.dart' show changeCloudFolder;
import '../widgets/series_lock.dart' show privateReadingIsPro;
import '../widgets/pro_sheet.dart';
import '../widgets/cover_flight_route.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_library.dart';
import '../widgets/look_parts.dart';
import '../widgets/look_series.dart';
import '../widgets/look_stats.dart' show LookPageHead;
import 'reader_screen.dart';

// ponytail: drawn in look D under the old look too, which goes away.

String _comics(int n) => n == 1 ? '1 comic' : '$n comics';

Route<void> _route(String name, WidgetBuilder builder) =>
    MaterialPageRoute<void>(settings: RouteSettings(name: name), builder: builder);

/// Picks the folder of a cloud that becomes the Library: a page per folder,
/// so Back goes up one.
class CloudFolderPage extends ConsumerStatefulWidget {
  final CloudDrive drive;

  /// What they call it: Dropbox.
  final String cloud;

  /// Null at the top.
  final CloudFolder? folder;

  /// Saves the choice and closes these pages.
  final Future<void> Function(CloudFolder folder) onPick;

  const CloudFolderPage(
      {super.key,
      required this.drive,
      required this.cloud,
      this.folder,
      required this.onPick});

  @override
  ConsumerState<CloudFolderPage> createState() => _CloudFolderPageState();
}

class _CloudFolderPageState extends ConsumerState<CloudFolderPage> {
  late Future<CloudListing> _listing = _list();
  bool _busy = false;

  CloudFolder get _folder => widget.folder ?? widget.drive.root;

  Future<CloudListing> _list() async {
    final l = await widget.drive.list(_folder);
    l.folders.sort((a, b) => compareNatural(a.name, b.name));
    return l;
  }

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      await widget.onPick(_folder);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _open(CloudFolder f) => Navigator.of(context).push(_route(
      '/cloud/folder',
      (_) => CloudFolderPage(
          drive: widget.drive,
          cloud: widget.cloud,
          folder: f,
          onPick: widget.onPick)));

  @override
  Widget build(BuildContext context) {
    final s = context.scheme;
    final margin = lookMargin(context);
    final whole = _folder.isWhole;
    return Scaffold(
      backgroundColor: s.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LookPageHead(whole ? 'Pick a folder' : _folder.name),
          Expanded(
            child: FutureBuilder<CloudListing>(
              future: _listing,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: margin),
                    child: Align(
                        alignment: Alignment.topLeft,
                        child: Text('Opening…',
                            style: TextStyle(fontSize: 16.5, color: s.t2))),
                  );
                }
                if (snap.hasError) {
                  final e = snap.error;
                  return SingleChildScrollView(
                    child: LookMessage(
                      title: 'No answer',
                      line: cloudProblemText(
                          e is CloudException ? e.problem : CloudProblem.other,
                          widget.cloud),
                      actions: [
                        LookPlainButton('Try again', onTap: () {
                          // Not an arrow: that would hand setState the future.
                          setState(() {
                            _listing = _list();
                          });
                        }),
                      ],
                    ),
                  );
                }
                final l = snap.data!;
                return ListView(
                  padding: EdgeInsets.fromLTRB(margin, 2, margin, 24),
                  children: [
                    Text(
                      whole
                          ? 'Open the folder your comics are in. SpinRack shows '
                              'that folder and everything inside it.'
                          : l.files.isEmpty
                              ? l.folders.isEmpty
                                  ? 'There are no comics here.'
                                  : 'Comics in the folders below count too.'
                              : '${_comics(l.files.length)} right here'
                                  '${l.folders.isEmpty ? '.' : ', and what the folders below hold.'}',
                      style:
                          TextStyle(fontSize: 16.5, height: 1.35, color: s.t2),
                    ),
                    const SizedBox(height: 12),
                    if (l.folders.isNotEmpty) const LookRule(),
                    for (final f in l.folders)
                      LookRow(f.name,
                          icon: Icons.folder_outlined,
                          trailing: Icon(Icons.chevron_right_rounded,
                              size: 24, color: s.t2),
                          onTap: _busy ? null : () => _open(f)),
                  ],
                );
              },
            ),
          ),
          if (!whole || widget.drive.takesWhole)
            _bottom(context, margin, whole),
        ],
      ),
    );
  }

  Widget _bottom(BuildContext context, double margin, bool whole) {
    final s = context.scheme;
    return Container(
      decoration: BoxDecoration(
          color: s.bg, border: Border(top: BorderSide(color: s.ink, width: 2))),
      padding: EdgeInsets.fromLTRB(
          margin, 12, margin, MediaQuery.paddingOf(context).bottom + 14),
      child: Align(
        alignment: Alignment.center,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: whole
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LookPlainButton(
                        _busy ? 'Opening…' : 'Use all of ${widget.cloud}',
                        onTap: _busy ? null : _pick),
                    const SizedBox(height: 6),
                    Text('Slower, and PDFs and ePUBs are left out.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 14, color: s.t2)),
                  ],
                )
              : LookButton(
                  label: 'Use this folder',
                  semanticLabel: 'Use the folder ${_folder.name}',
                  colors: highlightStripe(ref),
                  busy: _busy,
                  onTap: _pick),
        ),
      ),
    );
  }
}

/// The active cloud's folders with their comics in them, as they are kept
/// there. From the last sync, so it opens at once and works offline; pulling
/// down looks again.
class CloudBrowsePage extends ConsumerWidget {
  /// Below the library folder; empty at the top.
  final String path;
  const CloudBrowsePage({super.key, this.path = ''});

  static void open(BuildContext context, [String path = '']) =>
      Navigator.of(context)
          .push(_route('/cloud/browse', (_) => CloudBrowsePage(path: path)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = context.scheme;
    final margin = lookMargin(context);
    final top = ref.watch(cloudFolderProvider);
    final type = ref.watch(activeSourceProvider.select((s) => s.type));
    final cloud = type.label;
    final all = ref.watch(cloudFilesProvider).value;
    final below = path.isEmpty ? '' : '$path/';
    final here = <CloudShelfFile>[];
    final folders = <String, int>{};
    for (final f in all ?? const <CloudShelfFile>[]) {
      final folder = f.file.folder;
      if (folder == path) {
        here.add(f);
      } else if (folder.startsWith(below)) {
        folders.update(folder.substring(below.length).split('/').first,
            (n) => n + 1,
            ifAbsent: () => 1);
      }
    }
    here.sort((a, b) => compareNatural(a.file.name, b.file.name));
    final names = folders.keys.toList()..sort(compareNatural);
    final mixed = here.map((f) => f.seriesId).toSet().length > 1;
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: s.bg,
      body: RefreshIndicator(
        color: s.tx,
        backgroundColor: s.bg,
        onRefresh: () {
          HapticFeedback.mediumImpact();
          return ref.read(serverActionsProvider).syncNow();
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
                // A folder of only a locked series, open when it was locked,
                // doesn't keep its name either.
                child: LookPageHead(path.isNotEmpty &&
                        (all == null || names.isNotEmpty || here.isNotEmpty)
                    ? p.posix.basename(path)
                    : (top?.isWhole ?? true)
                        ? cloud
                        : top!.name)),
            if (type.picksComics)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(margin, 2, margin, 10),
                  child: LookPlainButton('Pick more comics',
                      icon: Icons.library_add_outlined,
                      onTap: () => changeCloudFolder(
                          context, ref, ref.read(activeSourceProvider))),
                ),
              ),
            if (all != null && names.isEmpty && here.isEmpty)
              const SliverToBoxAdapter(
                child: LookMessage(
                    title: 'No comics yet',
                    line: 'Pull down to look again.'),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(margin, 2, margin, 0),
              sliver: SliverList.list(children: [
                if (names.isNotEmpty) const LookRule(),
                for (final n in names)
                  LookRow(n,
                      icon: Icons.folder_outlined,
                      subtitle: _comics(folders[n]!),
                      trailing: Icon(Icons.chevron_right_rounded,
                          size: 24, color: s.t2),
                      onTap: () => open(context, '$below$n')),
              ]),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                  margin,
                  names.isEmpty ? 6 : 20,
                  margin,
                  MediaQuery.paddingOf(context).bottom + 28),
              sliver: SliverGrid.builder(
                gridDelegate: LookGridDelegate(
                    minWidth: width >= 700 ? 112 : 88,
                    words: lookIssueWords(lookTileScaler(context), mixed)),
                itemCount: here.length,
                itemBuilder: (context, i) => _CloudTile(here[i], mixed: mixed),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CloudTile extends ConsumerWidget {
  final CloudShelfFile comic;

  /// Other series are in this folder: say which this is.
  final bool mixed;
  const _CloudTile(this.comic, {required this.mixed});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final at = ref.watch(comicProgressProvider(comic.comicId)).value;
    final done = at != null && at.totalPages > 0 && at.currentPage >= at.totalPages;
    final issue = SeriesIssue(
      id: comic.comicId,
      name: comic.name,
      number: comic.number,
      annual: isAnnualFile(comic.name),
      title: mixed && comic.number != null ? comic.seriesName : null,
      coverUrl: '',
      status: at == null
          ? 'unread'
          : done
              ? 'completed'
              : 'in_progress',
      currentPage: at?.currentPage,
      totalPages: at?.totalPages,
    );
    void open({bool private = false}) =>
        Navigator.of(context).push(readerRoute<void>(
          context,
          comicId: comic.comicId,
          builder: (_) => ReaderScreen(
            comicId: comic.comicId,
            comicPath: comic.file.name,
            seriesId: comic.seriesId,
            seriesName: comic.seriesName,
            initialPage: done ? 0 : at?.currentPage ?? 0,
            private: private,
          ),
        ));
    return LookIssueTile(
      issue: issue,
      titled: mixed,
      onTap: open,
      onLongPress: () {
        HapticFeedback.mediumImpact();
        showLookSheet<void>(
          context,
          (_) => LookIssueMenu(
              issue: issue,
              seriesId: comic.seriesId,
              seriesName: comic.seriesName,
              onPrivate: () {
                if (requirePro(context, ref,
                reason: privateReadingIsPro, feature: ProFeature.private)) {
                  open(private: true);
                }
              },
              page: context),
        );
      },
    );
  }
}
