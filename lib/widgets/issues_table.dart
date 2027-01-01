import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../models/series.dart';
import '../providers/accent_provider.dart';
import '../providers/connectivity_provider.dart';
import '../providers/mac_series_page.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../services/table_selection.dart';
import 'annual_sheets.dart';
import 'cover_picture.dart';
import 'cut_text.dart';
import 'issue_preview.dart';
import 'joined_series.dart';
import 'issue_list_view.dart' show WritebackBadge;
import 'mac_details_editor.dart';
import 'mark_with_undo.dart';
import 'pick_issue.dart';
import 'series_menu.dart';
import 'shop_parts.dart';

export '../providers/mac_series_page.dart' show IssueSort;

typedef IssueMarker = Future<void> Function(
    BuildContext context, List<SeriesIssue> issues,
    {required bool read});

/// The order of issue numbers: ½ < 1 < 1.5 < 2 < 2A < 10 < 10A; ones that don't
/// start with a number after those (by text); missing numbers are handled by the
/// caller.
int compareIssueNumbers(String a, String b) {
  final x = _issueNumber(a), y = _issueNumber(b);
  if (x == null || y == null) {
    if (x != null) return -1;
    if (y != null) return 1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  }
  final c = x.$1.compareTo(y.$1);
  return c != 0 ? c : x.$2.compareTo(y.$2);
}

const _fractions = {'½': 0.5, '¼': 0.25, '¾': 0.75, '⅓': 1 / 3, '⅔': 2 / 3};

/// 1/2 is one half; 5/6 is a comic with both numbers.
final _half = RegExp(r'^1/([234])(?!\d)');
final _digits = RegExp(r'^-?(\d+(\.\d+)?|\.\d+)');

/// The number [text] starts with, and what follows it; null when it starts with
/// none.
(double, String)? _issueNumber(String text) {
  var rest = text.trim().toLowerCase();
  double? value;
  if (_half.firstMatch(rest) case final m?) {
    value = 1 / int.parse(m[1]!);
    rest = rest.substring(m.end);
  } else if (_digits.firstMatch(rest) case final m?) {
    value = double.parse(m[0]!);
    rest = rest.substring(m.end);
  }
  if (rest.isNotEmpty && _fractions[rest[0]] != null) {
    value = (value ?? 0) + _fractions[rest[0]]!;
    rest = rest.substring(1);
  }
  return value == null ? null : (value, rest.trim());
}

/// The file's type, as Finder's list says it: "CBZ". Empty without one.
String fileKind(SeriesIssue i) {
  final dot = i.name.lastIndexOf('.');
  final end = dot < 0 ? '' : i.name.substring(dot + 1);
  return RegExp(r'^\w{2,4}$').hasMatch(end) ? end.toUpperCase() : '';
}

/// "24.3 MB", counted as Finder counts.
String fileSize(int bytes) {
  final mb = bytes / 1000000;
  return mb >= 1000
      ? '${(mb / 1000).toStringAsFixed(2)} GB'
      : mb >= 1
          ? '${mb.toStringAsFixed(1)} MB'
          : '${(bytes / 1000).ceil()} KB';
}

/// "2026-12-31", as the cover dates beside it.
String _day(DateTime d) => d.toIso8601String().split('T').first;

/// [issues] sorted by [sort]; issues missing the sorted value go last either
/// way. [sizes] are the files', by the comics' ids.
List<SeriesIssue> sortIssues(
    List<SeriesIssue> issues, IssueSort sort, bool ascending,
    {Map<String, int> sizes = const {}}) {
  Comparable? key(SeriesIssue i) => switch (sort) {
        IssueSort.number => (i.number?.isNotEmpty ?? false) ? i.number : null,
        IssueSort.title => (i.title ?? i.displayName).toLowerCase(),
        IssueSort.file => i.name.toLowerCase(),
        IssueSort.date => (i.coverDate?.isNotEmpty ?? false) ? i.coverDate : null,
        IssueSort.pages => issuePages(i),
        IssueSort.size => sizes[i.id],
        IssueSort.kind => fileKind(i).isEmpty ? null : fileKind(i),
        IssueSort.added => i.addedAt,
        IssueSort.status => const ['unread', 'in_progress', 'completed'].indexOf(i.status),
      };
  final out = [...issues];
  out.sort((a, b) {
    // Annual 1 isn't #1: annuals keep to themselves, after the rest.
    if (sort == IssueSort.number && a.annual != b.annual) return a.annual ? 1 : -1;
    final ka = key(a), kb = key(b);
    if (ka == null || kb == null) return ka == null ? (kb == null ? 0 : 1) : -1;
    final c = sort == IssueSort.number
        ? compareIssueNumbers(ka as String, kb as String)
        : ka.compareTo(kb);
    return ascending ? c : -c;
  });
  return out;
}

/// How many pages [i] has; null when nobody knows. A device that marked a comic
/// it never opened as read said 1.
int? issuePages(SeriesIssue i) =>
    i.filePages ?? ((i.totalPages ?? 0) > 1 ? i.totalPages : null);

String issueStatusLabel(SeriesIssue i) => switch (i.status) {
      'completed' => 'Read',
      'in_progress' when i.currentPage != null && i.totalPages != null =>
        'Page ${i.currentPage! + 1} of ${i.totalPages}',
      'in_progress' => 'In progress',
      _ => 'Unread',
    };

/// What VoiceOver says of [i]'s row: "#3, The Hunt, file Saga 003.cbz, 24 pages,
/// Unread, selected". The words say what is selected too, whatever the row's
/// role makes of it.
String issueRowSentence(SeriesIssue i,
        {required bool selected, List<String> more = const []}) => [
      if (i.isNumbered) i.displayName,
      if (i.title?.isNotEmpty ?? false) i.title,
      'file ${i.name}',
      if (i.coverDate?.isNotEmpty ?? false) 'cover date ${i.coverDate}',
      if (issuePages(i) case final n?) n == 1 ? '1 page' : '$n pages',
      ...more,
      issueStatusLabel(i),
      if (i.writebackStatus == 'error')
        i.writebackError ?? 'its details could not be written to the file',
      if (selected) 'selected',
    ].join(', ');

/// Where [issue]'s file is. A series can keep comics in folders inside its own
/// ("Naruto/Volume 1"), which only the id knows: on a Gutter server it is the
/// file's path from the library folder ("Naruto/Volume 1/Ch 1.cbz").
String issuePath(String folderPath, SeriesIssue issue) {
  // One from a joined series, or kept in another library folder.
  final away = issue.libraryFolder;
  final folder = away ?? folderPath;
  try {
    final parts =
        utf8.decode(base64Url.decode(base64Url.normalize(issue.id))).split('/');
    if (parts.last == issue.name) {
      for (var i = parts.length - 1; i > 0; i--) {
        if (folder.endsWith('/${parts.take(i).join('/')}')) {
          return '$folder/${parts.skip(i).join('/')}';
        }
      }
      if (away != null) return '$away/${parts.join('/')}';
    }
  } on FormatException {
    // Not a path.
  }
  return '$folder/${issue.name}';
}

/// The comics of [detail] that are read before [issue] and aren't yet: its
/// annuals too, where they fall in the reading order.
List<SeriesIssue> unreadBefore(SeriesDetail detail, SeriesIssue issue) {
  final run = detail.inReadingOrder;
  final at = run.indexWhere((i) => i.id == issue.id);
  return [
    for (final i in run.take(at < 0 ? 0 : at))
      if (i.status != 'completed') i,
  ];
}

/// The right-click menu for [issues] of a series, clicked on [clicked].
Future<void> showIssuesMenu(
    BuildContext context, WidgetRef ref, Offset at, List<SeriesIssue> issues,
    {required SeriesIssue clicked,
    required String seriesId,
    required String folderPath,
    SeriesDetail? detail,
    VoidCallback? onOpen,
    VoidCallback? onPreview,
    IssueMarker mark = markIssues}) async {
  final files = [
    if (folderPath.isNotEmpty &&
        ref.read(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:'))
      for (final i in issues)
        // One in the annuals' own folder isn't in this series'.
        if (i.annualSeriesId == null) issuePath(folderPath, i),
  ];
  final editable = issues.length == 1 &&
      ref.read(libraryFeaturesProvider) &&
      ref.read(connectivityProvider);
  final canPick =
      ref.read(detailSourcesProvider(seriesId)).value?.canPick ?? false;
  final own = detail == null ? null : annualSeriesOf(detail, clicked);
  // The series the comic's file is in: a joined one keeps its own details.
  final home = clicked.joinedSeriesId ??
      clicked.annualSeriesId ??
      detail?.id ??
      seriesId;
  final cover = ref.read(detailSourcesProvider(seriesId)).value?.coverComic;
  // For who comes to LCS halfway through a long series.
  final before = detail == null || issues.length > 1
      ? const <SeriesIssue>[]
      : unreadBefore(detail, clicked);
  final picture = (
    id: clicked.id,
    name: clicked.enrichedDisplayTitle ?? clicked.displayName,
    series: false,
  );
  final choice = await showShopMenu<String>(context, at, [
    if (onOpen != null) const ShopMenuItem('open', 'Open'),
    if (onPreview != null) const ShopMenuItem('preview', 'Preview'),
    const ShopMenuItem('read', 'Mark as Read'),
    const ShopMenuItem('unread', 'Mark as Unread'),
    if (before.isNotEmpty)
      const ShopMenuItem('before', 'Mark All Before This as Read'),
    // Queues hold series, not issues.
    const ShopMenuItem('queue', 'Queues of This Series', submenu: true),
    if (files.isNotEmpty) const ShopMenuItem('finder', 'Show in Finder'),
    // One at a time: comics don't share a title or a number.
    if (editable) const ShopMenuItem('edit', 'Edit Details…', divided: true),
    if (editable && canPick) const ShopMenuItem('pick', 'Pick Issue…'),
    if (editable)
      cover == clicked.id
          ? const ShopMenuItem('usual', 'Use the Usual Series Cover')
          : const ShopMenuItem('cover', 'Use as Series Cover'),
    if (editable) const ShopMenuItem('picture', 'Choose a Cover…'),
    if (editable && clicked.ownCover)
      const ShopMenuItem('no picture', 'Take My Cover Away'),
    if (detail != null && clicked.movable) ...[
      const ShopMenuItem('order', 'Choose When to Read It…', divided: true),
      if (own != null) const ShopMenuItem('out', 'Show as Its Own Series'),
    ],
  ]);
  if (!context.mounted) return;
  switch (choice) {
    case 'open':
      onOpen!();
    case 'preview':
      onPreview!();
    case 'read' || 'unread':
      await mark(context, issues, read: choice == 'read');
    case 'before':
      await mark(context, before, read: true);
    case 'queue':
      await showQueuesMenu(context, at, seriesId, detail?.name ?? 'the series');
    case 'finder':
      await ref.read(macServerClientProvider).revealAllInFinder(files);
    case 'edit':
      await showIssueEditor(context, clicked, home);
    case 'pick':
      await showPickIssue(context, clicked, clicked.joinedSeriesId ?? seriesId);
    case 'cover' || 'usual':
      await chooseSeriesCover(
          context, seriesId, choice == 'cover' ? clicked.id : null);
    case 'picture':
      await chooseOwnCover(context, picture);
    case 'no picture':
      await setOwnCover(ProviderScope.containerOf(context, listen: false),
          ScaffoldMessenger.maybeOf(context), picture, null);
    case 'order':
      await chooseReadAfter(context, detail!, clicked);
    case 'out':
      await takeAnnualOut(context, own!, detail!);
  }
}

/// The desktop Issues table: sortable columns, Finder-style multi-select,
/// a right-click menu, double-click or Return to read. The arrow keys move the
/// selection (with ⇧ they stretch it) and ⌃Return opens its menu. The title and the
/// narrower columns drop out as the pane narrows; the file never does.
class IssuesTable extends ConsumerStatefulWidget {
  final String seriesId;
  final List<SeriesIssue> issues;

  /// The series' folder on the server, for Show in Finder.
  final String folderPath;

  /// The series, for what only an annual's menu has.
  final SeriesDetail? detail;
  final void Function(SeriesIssue)? onOpen;

  /// Hears which comic was chosen; null when none is.
  final ValueChanged<SeriesIssue?>? onChosen;

  @visibleForTesting
  final IssueMarker markIssueOverride;

  const IssuesTable({
    super.key,
    required this.seriesId,
    required this.issues,
    this.folderPath = '',
    this.detail,
    this.onOpen,
    this.onChosen,
    this.markIssueOverride = markIssues,
  });

  @override
  ConsumerState<IssuesTable> createState() => _IssuesTableState();
}

class _IssuesTableState extends ConsumerState<IssuesTable> {
  FilesLook get _look => ref.read(filesLookProvider);
  Map<String, int> _sizes = const {};
  late List<SeriesIssue> _rows;
  final _sel = TableSelection();
  final _focus = FocusNode(debugLabel: 'issues table');
  final _scroll = ScrollController();
  final _list = GlobalKey();
  double get _rowHeight => grown(context, 32);

  /// The columns of one width; the title shares what is left with the file.
  static const _normalWidths = {
    IssueSort.date: 100.0,
    IssueSort.pages: 70.0,
    IssueSort.size: 80.0,
    IssueSort.kind: 60.0,
    IssueSort.added: 100.0,
    IssueSort.status: 110.0,
  };

  Map<IssueSort, double> get _widths =>
      _normalWidths.map((c, w) => MapEntry(c, grown(context, w)));

  /// The row the arrow keys go on from.
  int? _at;

  @override
  void initState() {
    super.initState();
    _rows = _sorted();
    ref.listenManual(filesLookProvider, (was, now) {
      if ((was?.sort, was?.ascending) != (now.sort, now.ascending)) {
        setState(_resort);
      }
    });
    // The file sizes come from the server, after the comics.
    ref.listenManual(
        detailSourcesProvider(widget.seriesId).select((s) => s.value?.sizes),
        (_, sizes) {
      if (sizes == null) return;
      setState(() {
        _sizes = sizes;
        if (_look.sort == IssueSort.size) _resort();
      });
    }, fireImmediately: true);
  }

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    final tell = widget.onChosen;
    if (tell == null) return;
    final at = _at;
    final now = at != null && at < _rows.length && _sel.selected.contains(at)
        ? _rows[at]
        : _selected.firstOrNull;
    if (now?.id == _told) return;
    _told = now?.id;
    tell(now);
  }

  /// The one [IssuesTable.onChosen] heard of last.
  String? _told;

  List<SeriesIssue> _sorted() =>
      sortIssues(widget.issues, _look.sort, _look.ascending, sizes: _sizes);

  @override
  void didUpdateWidget(IssuesTable old) {
    super.didUpdateWidget(old);
    if (!identical(old.issues, widget.issues)) _resort();
  }

  @override
  void dispose() {
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  List<SeriesIssue> get _selected =>
      [for (final i in _sel.selected.toList()..sort()) if (i < _rows.length) _rows[i]];

  /// Re-sorts and reselects the same issues by id.
  void _resort() {
    final ids = _selected.map((i) => i.id).toSet();
    final at = _at == null || _at! >= _rows.length ? null : _rows[_at!].id;
    _rows = _sorted();
    _sel.clear();
    for (var k = 0; k < _rows.length; k++) {
      if (ids.contains(_rows[k].id)) _sel.toggle(k);
    }
    final now = _rows.indexWhere((i) => i.id == at);
    _at = now < 0 ? null : now;
  }

  void _press(int row) {
    _focus.requestFocus();
    final keys = HardwareKeyboard.instance;
    setState(() {
      _at = row;
      if (keys.isShiftPressed) {
        _sel.extend(row);
      } else if (keys.isMetaPressed) {
        _sel.toggle(row);
      } else {
        _sel.click(row);
      }
    });
  }

  /// VoiceOver's press: as a click, whatever keys are held for VoiceOver.
  void _select(int row) {
    _focus.requestFocus();
    setState(() {
      _at = row;
      _sel.click(row);
    });
  }

  /// Selects [row], or as far as it when [stretch]ing, and shows it.
  void _moveTo(int row, {bool stretch = false, bool say = true}) {
    if (_rows.isEmpty) return;
    final k = row.clamp(0, _rows.length - 1);
    // Not from under the preview, which has the keys.
    if (say) _focus.requestFocus();
    setState(() {
      _at = k;
      stretch ? _sel.extend(k) : _sel.click(k);
    });
    if (_scroll.hasClients) {
      final p = _scroll.position, top = k * _rowHeight;
      if (top < p.pixels) {
        p.jumpTo(top);
      } else if (top + _rowHeight > p.pixels + p.viewportDimension) {
        p.jumpTo(top + _rowHeight - p.viewportDimension);
      }
    }
    // The keyboard's focus stays on the table, so nothing else would say it.
    if (say && SemanticsBinding.instance.semanticsEnabled) {
      SemanticsService.sendAnnouncement(
          View.of(context),
          issueRowSentence(_rows[k], selected: _sel.selected.contains(k)),
          Directionality.of(context));
    }
  }

  void _step(int by, {bool stretch = false}) {
    final at = _at;
    _moveTo(at == null ? (by > 0 ? 0 : _rows.length - 1) : at + by,
        stretch: stretch);
  }

  /// The menu of what is selected, beside the row the keys are on.
  void _keyMenu() {
    final row = _at != null && _sel.selected.contains(_at)
        ? _at
        : _sel.selected.firstOrNull;
    final list = _list.currentContext?.findRenderObject() as RenderBox?;
    if (row == null || row >= _rows.length || list == null) return;
    final y = (row + 0.5) * _rowHeight - _scroll.offset;
    _menu(row, list.localToGlobal(Offset(60, y.clamp(0, list.size.height))));
  }

  void _open() {
    final first = _selected.firstOrNull;
    if (first != null) widget.onOpen?.call(first);
  }

  /// Space: a look at the comic the keys are on, as Finder's Quick Look.
  Future<void> _preview([int? row]) async {
    final at = row ?? _at ?? _sel.selected.firstOrNull;
    if (at == null || at >= _rows.length) return;
    final rows = _rows;
    await showIssuePreview(context, rows, at,
        onShow: (i) {
          final k = _rows.indexWhere((r) => r.id == i.id);
          if (k >= 0) _moveTo(k, say: false);
        },
        onOpen: widget.onOpen);
    if (mounted) _focus.requestFocus();
  }

  /// The menu of the columns, at [at].
  Future<void> _chooseColumns(Offset at, Set<IssueSort> shown) async {
    final chosen = _look.columns;
    final pick = await showShopMenu<IssueSort>(context, at, [
      for (final MapEntry(key: column, value: name) in fileColumns.entries)
        ShopMenuItem(
            column,
            chosen.contains(column) && !shown.contains(column)
                ? '$name (window too narrow)'
                : name,
            checked: chosen.contains(column)),
    ]);
    if (pick != null) ref.read(filesLookProvider.notifier).toggle(pick);
  }

  Future<void> _menu(int row, Offset at) async {
    _focus.requestFocus();
    setState(() {
      _at = row;
      if (!_sel.selected.contains(row)) _sel.click(row);
    });
    await showIssuesMenu(context, ref, at, _selected,
        clicked: _rows[row],
        seriesId: widget.seriesId,
        folderPath: widget.folderPath,
        detail: widget.detail,
        onOpen: widget.onOpen == null ? null : _open,
        onPreview: () => _preview(row),
        mark: widget.markIssueOverride);
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _table(context, box.maxWidth));

  Widget _table(BuildContext context, double width) {
    final s = context.scheme;
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    final look = ref.watch(filesLookProvider);
    // The number, some of the file's name, and the button for the columns.
    final widths = _widths, number = grown(context, 48);
    var room = width - 24 - number - 150 - 28;
    final shown = <IssueSort>{};
    for (final column in look.columns) {
      // Without titles that column would only repeat the number or the file.
      if (column == IssueSort.title &&
          !widget.issues.any((i) => i.title?.isNotEmpty ?? false)) {
        continue;
      }
      room -= widths[column] ?? 200;
      if (room < 0) break;
      shown.add(column);
    }
    final titles = shown.contains(IssueSort.title);
    final fixed = [
      for (final column in fileColumns.keys)
        if (widths[column] != null && shown.contains(column)) column,
    ];
    String words(SeriesIssue i, IssueSort column) => switch (column) {
          IssueSort.date => i.coverDate ?? '',
          IssueSort.pages => '${issuePages(i) ?? ''}',
          IssueSort.size =>
            _sizes[i.id] == null ? '' : fileSize(_sizes[i.id]!),
          IssueSort.kind => fileKind(i),
          IssueSort.added => i.addedAt == null ? '' : _day(i.addedAt!),
          _ => issueStatusLabel(i),
        };
    TextStyle cell([Color? c]) => TextStyle(fontSize: 13, color: c ?? s.tx);

    Widget header(String label, IssueSort sort, {int flex = 0, double? width}) {
      final active = look.sort == sort;
      void sortBy() => ref.read(filesLookProvider.notifier).sortBy(sort);
      final child = Semantics(
        container: true,
        button: true,
        label: [
          sort == IssueSort.number ? 'Number' : label,
          if (active) look.ascending ? 'sorted ascending' : 'sorted descending',
        ].join(', '),
        excludeSemantics: true,
        onTap: sortBy,
        child: InkWell(
          onTap: sortBy,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: active ? s.tx : s.t3)),
              ),
              if (active)
                Icon(look.ascending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 12, color: s.t2),
            ]),
          ),
        ),
      );
      return flex > 0 ? Expanded(flex: flex, child: child) : SizedBox(width: width, child: child);
    }

    Widget row(int k) {
      final i = _rows[k];
      final selected = _sel.selected.contains(k);
      return ShopMenuTarget(
        name: i.isNumbered ? i.displayName : i.name,
        onMenu: (at) => _menu(k, at),
        child: Semantics(
          container: true,
          button: true,
          selected: selected,
          label: issueRowSentence(i, selected: selected, more: [
            for (final column in const [IssueSort.size, IssueSort.added])
              if (shown.contains(column) && words(i, column).isNotEmpty)
                column == IssueSort.added
                    ? 'added ${words(i, column)}'
                    : words(i, column),
          ]),
          excludeSemantics: true,
          onTap: () => _select(k),
          child: Listener(
            onPointerDown: (e) {
              if (!isMenuClick(e)) _press(k);
            },
            child: GestureDetector(
              onDoubleTap: () => widget.onOpen?.call(i),
              child: Container(
                key: ValueKey('issue-row-${i.id}'),
                height: _rowHeight,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: selected
                    ? accent.withValues(alpha: 0.22)
                    : k.isOdd
                        ? s.s1
                        : Colors.transparent,
                child: Row(children: [
                  SizedBox(
                      width: number,
                      child: Text(
                          i.annual ? 'A${i.number ?? ''}' : i.number ?? '',
                          maxLines: 1,
                          style: cell())),
                  if (titles)
                    Expanded(
                      flex: 2,
                      child: CutText(i.title ?? i.displayName, style: cell()),
                    ),
                  Expanded(
                    flex: 3,
                    child: Row(children: [
                      Flexible(
                        child: CutText(i.name,
                            style: cell(titles ? s.t2 : s.tx)),
                      ),
                      if (i.writebackStatus != null)
                        Tooltip(
                          message: i.writebackError ?? '',
                          child: WritebackBadge(issue: i),
                        ),
                      const SizedBox(width: 12),
                    ]),
                  ),
                  for (final column in fixed)
                    SizedBox(
                        width: widths[column],
                        child: Text(words(i, column),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: cell(s.t2))),
                  const SizedBox(width: 28),
                ]),
              ),
            ),
          ),
        ),
      );
    }

    return CallbackShortcuts(
      bindings: {
        for (final stretch in const [false, true]) ...{
          SingleActivator(LogicalKeyboardKey.arrowDown, shift: stretch): () =>
              _step(1, stretch: stretch),
          SingleActivator(LogicalKeyboardKey.arrowUp, shift: stretch): () =>
              _step(-1, stretch: stretch),
          SingleActivator(LogicalKeyboardKey.home, shift: stretch): () =>
              _moveTo(0, stretch: stretch),
          SingleActivator(LogicalKeyboardKey.end, shift: stretch): () =>
              _moveTo(_rows.length - 1, stretch: stretch),
        },
        for (final k in menuKeys) k: _keyMenu,
        const SingleActivator(LogicalKeyboardKey.space): _preview,
      },
      child: Shortcuts(
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.keyA, meta: true):
              SelectAllTextIntent(SelectionChangedCause.keyboard),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        child: Actions(
          actions: {
            // The Edit menu's Select All sends this too.
            SelectAllTextIntent: CallbackAction<SelectAllTextIntent>(
                onInvoke: (_) => setState(() => _sel.all(_rows.length))),
            ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _open()),
          },
          child: Focus(
            focusNode: _focus,
            // Reached with Tab, it shows where it is.
            onFocusChange: (_) {
              if (_focus.hasPrimaryFocus && _sel.selected.isEmpty) _moveTo(0);
            },
            child: Column(children: [
              // A right-click too, as on the columns of Finder's list. The button
              // is there for VoiceOver.
              Listener(
                onPointerDown: (e) {
                  if (isMenuClick(e)) _chooseColumns(e.position, shown);
                },
                child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  header('#', IssueSort.number, width: number),
                  if (titles) header('Title', IssueSort.title, flex: 2),
                  header('File', IssueSort.file, flex: 3),
                  for (final column in fixed)
                    header(fileColumns[column]!, column, width: widths[column]),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: Builder(
                      builder: (context) => IconButton(
                        tooltip: 'Choose columns',
                        padding: EdgeInsets.zero,
                        icon: Icon(Icons.view_column_outlined,
                            size: 17, color: s.t2),
                        onPressed: () {
                          final box = context.findRenderObject()! as RenderBox;
                          _chooseColumns(
                              box.localToGlobal(
                                  box.size.bottomLeft(const Offset(0, 4))),
                              shown);
                        },
                      ),
                    ),
                  ),
                ]),
                ),
              ),
              Container(height: 0.5, color: s.hair),
              Expanded(
                child: ListView.builder(
                  key: _list,
                  controller: _scroll,
                  itemExtent: _rowHeight,
                  itemCount: _rows.length,
                  itemBuilder: (_, k) => row(k),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
