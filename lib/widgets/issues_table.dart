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
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../providers/review_provider.dart';
import '../providers/source_provider.dart';
import '../services/table_selection.dart';
import 'annual_sheets.dart';
import 'cut_text.dart';
import 'issue_list_view.dart' show WritebackBadge;
import 'mac_details_editor.dart';
import 'mark_with_undo.dart';
import 'pick_issue.dart';
import 'series_menu.dart';
import 'shop_parts.dart';

enum IssueSort { number, title, file, date, pages, status }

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

/// [issues] sorted by [sort]; issues missing the sorted value go last either way.
List<SeriesIssue> sortIssues(List<SeriesIssue> issues, IssueSort sort, bool ascending) {
  Comparable? key(SeriesIssue i) => switch (sort) {
        IssueSort.number => (i.number?.isNotEmpty ?? false) ? i.number : null,
        IssueSort.title => (i.title ?? i.displayName).toLowerCase(),
        IssueSort.file => i.name.toLowerCase(),
        IssueSort.date => (i.coverDate?.isNotEmpty ?? false) ? i.coverDate : null,
        IssueSort.pages => issuePages(i),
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
String issueRowSentence(SeriesIssue i, {required bool selected}) => [
      if (i.isNumbered) i.displayName,
      if (i.title?.isNotEmpty ?? false) i.title,
      'file ${i.name}',
      if (i.coverDate?.isNotEmpty ?? false) 'cover date ${i.coverDate}',
      if (issuePages(i) case final n?) n == 1 ? '1 page' : '$n pages',
      issueStatusLabel(i),
      if (i.writebackStatus == 'error')
        i.writebackError ?? 'its details could not be written to the file',
      if (selected) 'selected',
    ].join(', ');

/// Where [issue]'s file is. A series can keep comics in folders inside its own
/// ("Naruto/Volume 1"), which only the id knows: on a Gutter server it is the
/// file's path from the library folder ("Naruto/Volume 1/Ch 1.cbz").
String issuePath(String folderPath, SeriesIssue issue) {
  try {
    final parts =
        utf8.decode(base64Url.decode(base64Url.normalize(issue.id))).split('/');
    if (parts.last == issue.name) {
      for (var i = parts.length - 1; i > 0; i--) {
        if (folderPath.endsWith('/${parts.take(i).join('/')}')) {
          return '$folderPath/${parts.skip(i).join('/')}';
        }
      }
    }
  } on FormatException {
    // Not a path.
  }
  return '$folderPath/${issue.name}';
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
    IssueMarker mark = markIssues}) async {
  final local =
      ref.read(activeSourceProvider).baseUrl.startsWith('http://127.0.0.1:') &&
          // Its file is in the annuals' own folder, not this series'.
          clicked.annualSeriesId == null;
  final editable = issues.length == 1 &&
      ref.read(libraryFeaturesProvider) &&
      ref.read(connectivityProvider);
  final canPick =
      ref.read(detailSourcesProvider(seriesId)).value?.canPick ?? false;
  final own = detail == null ? null : annualSeriesOf(detail, clicked);
  // For who comes to LCS halfway through a long series.
  final before = detail == null || issues.length > 1
      ? const <SeriesIssue>[]
      : unreadBefore(detail, clicked);
  final choice = await showShopMenu<String>(context, at, [
    if (onOpen != null) const ShopMenuItem('open', 'Open'),
    const ShopMenuItem('read', 'Mark as Read'),
    const ShopMenuItem('unread', 'Mark as Unread'),
    if (before.isNotEmpty)
      const ShopMenuItem('before', 'Mark All Before This as Read'),
    // Queues hold series, not issues.
    const ShopMenuItem('queue', 'Queues of This Series', submenu: true),
    if (local && folderPath.isNotEmpty)
      const ShopMenuItem('finder', 'Show in Finder'),
    // One at a time: comics don't share a title or a number.
    if (editable) const ShopMenuItem('edit', 'Edit Details…', divided: true),
    if (editable && canPick) const ShopMenuItem('pick', 'Pick Issue…'),
    if (detail != null && clicked.movable) ...[
      const ShopMenuItem('order', 'Choose When to Read It…', divided: true),
      if (own != null) const ShopMenuItem('out', 'Show as Its Own Series'),
    ],
  ]);
  if (!context.mounted) return;
  switch (choice) {
    case 'open':
      onOpen!();
    case 'read' || 'unread':
      await mark(context, issues, read: choice == 'read');
    case 'before':
      await mark(context, before, read: true);
    case 'queue':
      await showQueuesMenu(context, at, seriesId, detail?.name ?? 'the series');
    case 'finder':
      await ref
          .read(macServerClientProvider)
          .revealInFinder(issuePath(folderPath, clicked));
    case 'edit':
      await showIssueEditor(
          context, clicked, clicked.annualSeriesId ?? detail?.id ?? seriesId);
    case 'pick':
      await showPickIssue(context, clicked, seriesId);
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

  @visibleForTesting
  final IssueMarker markIssueOverride;

  const IssuesTable({
    super.key,
    required this.seriesId,
    required this.issues,
    this.folderPath = '',
    this.detail,
    this.onOpen,
    this.markIssueOverride = markIssues,
  });

  @override
  ConsumerState<IssuesTable> createState() => _IssuesTableState();
}

class _IssuesTableState extends ConsumerState<IssuesTable> {
  var _sort = IssueSort.number;
  var _ascending = true;
  late List<SeriesIssue> _rows;
  final _sel = TableSelection();
  final _focus = FocusNode(debugLabel: 'issues table');
  final _scroll = ScrollController();
  final _list = GlobalKey();
  static const _rowHeight = 32.0;

  /// The row the arrow keys go on from.
  int? _at;

  @override
  void initState() {
    super.initState();
    _rows = sortIssues(widget.issues, _sort, _ascending);
  }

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
    _rows = sortIssues(widget.issues, _sort, _ascending);
    _sel.clear();
    for (var k = 0; k < _rows.length; k++) {
      if (ids.contains(_rows[k].id)) _sel.toggle(k);
    }
    final now = _rows.indexWhere((i) => i.id == at);
    _at = now < 0 ? null : now;
  }

  void _sortBy(IssueSort s) => setState(() {
        _ascending = s == _sort ? !_ascending : true;
        _sort = s;
        _resort();
      });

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
  void _moveTo(int row, {bool stretch = false}) {
    if (_rows.isEmpty) return;
    final k = row.clamp(0, _rows.length - 1);
    _focus.requestFocus();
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
    if (SemanticsBinding.instance.semanticsEnabled) {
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
        mark: widget.markIssueOverride);
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _table(context, box.maxWidth));

  Widget _table(BuildContext context, double width) {
    final s = context.scheme;
    final accent = ref.watch(accentProvider).value ?? AppTheme.accent;
    // Without titles that column would only repeat the number or the file.
    final titles = width >= 720 &&
        widget.issues.any((i) => i.title?.isNotEmpty ?? false);
    final dates = width >= 480, pages = width >= 640;
    TextStyle cell([Color? c]) => TextStyle(fontSize: 13, color: c ?? s.tx);

    Widget header(String label, IssueSort sort, {int flex = 0, double? width}) {
      final active = _sort == sort;
      final child = Semantics(
        container: true,
        button: true,
        label: [
          sort == IssueSort.number ? 'Number' : label,
          if (active) _ascending ? 'sorted ascending' : 'sorted descending',
        ].join(', '),
        excludeSemantics: true,
        onTap: () => _sortBy(sort),
        child: InkWell(
          onTap: () => _sortBy(sort),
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
                Icon(_ascending ? Icons.arrow_upward : Icons.arrow_downward,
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
          label: issueRowSentence(i, selected: selected),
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
                height: 32,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                color: selected
                    ? accent.withValues(alpha: 0.22)
                    : k.isOdd
                        ? s.s1
                        : Colors.transparent,
                child: Row(children: [
                  SizedBox(
                      width: 48,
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
                  if (dates)
                    SizedBox(
                        width: 100,
                        child: Text(i.coverDate ?? '',
                            maxLines: 1, style: cell(s.t2))),
                  if (pages)
                    SizedBox(
                        width: 70,
                        child: Text('${issuePages(i) ?? ''}', style: cell(s.t2))),
                  SizedBox(
                      width: 110,
                      child: Text(issueStatusLabel(i),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: cell(s.t2))),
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
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  header('#', IssueSort.number, width: 48),
                  if (titles) header('Title', IssueSort.title, flex: 2),
                  header('File', IssueSort.file, flex: 3),
                  if (dates) header('Cover date', IssueSort.date, width: 100),
                  if (pages) header('Pages', IssueSort.pages, width: 70),
                  header('Status', IssueSort.status, width: 110),
                ]),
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
