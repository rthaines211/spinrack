import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/review_item.dart' show DetailSources;
import '../models/series.dart';
import '../services/issue_gaps.dart';
import '../services/library_search.dart' show foldText;
import 'mac_library_provider.dart';
import 'providers.dart';

/// What the Mac's series page is set to: its search, which comics it leaves out
/// and how its list of files looks.

/// The search inside the open series; another series starts without one.
class SeriesFindNotifier extends Notifier<String> {
  @override
  String build() {
    ref.watch(desktopSeriesProvider);
    return '';
  }

  void set(String words) => state = words;
}

final seriesFindProvider =
    NotifierProvider<SeriesFindNotifier, String>(SeriesFindNotifier.new);

/// The focus of that search's field, for ⌘F.
final seriesFindFocusProvider = Provider<FocusNode>((ref) {
  final node = FocusNode(debugLabel: 'series find');
  ref.onDispose(node.dispose);
  return node;
});

/// The comics of [issues] that [words] fit: by number, title or, for one
/// without a number, its file. Digits are a number first of all: 21 finds #21
/// and #210, not every file from 2021.
List<SeriesIssue> findIssues(List<SeriesIssue> issues, String words) {
  final typed = words.trim();
  final number = RegExp(r'^#?0*(\d+(?:\.\d+)?)$').firstMatch(typed)?.group(1);
  final folded = foldText(typed);
  if (folded.isEmpty && number == null) return issues;
  bool has(String? text) =>
      folded.isNotEmpty && foldText(text ?? '').contains(folded);
  return [
    for (final i in issues)
      if (number != null
          ? (i.number ?? '')
                  .trim()
                  .replaceFirst(RegExp(r'^0+(?=\d)'), '')
                  .startsWith(number) ||
              !typed.startsWith('#') && has(i.title) ||
              !i.isNumbered && has(i.name)
          : has(i.displayName) || has(i.title) || has(i.name))
        i,
  ];
}

const _hideReadKey = 'mac_hide_read';

/// The series whose page leaves out the comics that are read.
class HideReadNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      {...?ref.watch(sharedPrefsProvider).getStringList(_hideReadKey)};

  void toggle(String seriesId) {
    state = state.contains(seriesId)
        ? ({...state}..remove(seriesId))
        : {...state, seriesId};
    ref.read(sharedPrefsProvider).setStringList(_hideReadKey, [...state]);
  }
}

final hideReadProvider =
    NotifierProvider<HideReadNotifier, Set<String>>(HideReadNotifier.new);

const _framesKey = 'mac_missing_frames';

/// Whether a missing issue has an empty frame between the covers.
class MissingFramesNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_framesKey) ?? true;

  void toggle() {
    state = !state;
    ref.read(sharedPrefsProvider).setBool(_framesKey, state);
  }
}

final missingFramesProvider =
    NotifierProvider<MissingFramesNotifier, bool>(MissingFramesNotifier.new);

const _detailsKey = 'mac_details_panel';

/// Whether the list of files has the details of the chosen one beside it. Null
/// until someone says: then it has where there is room.
class DetailsPanelNotifier extends Notifier<bool?> {
  @override
  bool? build() => ref.watch(sharedPrefsProvider).getBool(_detailsKey);

  void show(bool on) {
    state = on;
    ref.read(sharedPrefsProvider).setBool(_detailsKey, on);
  }
}

final detailsPanelProvider =
    NotifierProvider<DetailsPanelNotifier, bool?>(DetailsPanelNotifier.new);

/// A file with several issues: "Saga 007-008".
final _several = RegExp(r'(?:^|\D)(\d{1,4})\s*[-–+&]\s*#?(\d{1,4})(?:\D|$)');

/// The issues [d] lacks: as its match knows them ([sources]), or else, without
/// a match or while the server is off, the holes in its numbers.
List<int> missingFrom(SeriesDetail d, DetailSources? sources) {
  if (sources != null && sources.isMatched) {
    // The match knows this series' own comics, not those of one joined to it.
    final joined = {
      for (final i in d.regular)
        if (i.joinedSeriesId != null) int.tryParse(i.number?.trim() ?? ''),
    };
    return [
      for (final n in sources.missing)
        if (!joined.contains(n)) n,
    ];
  }
  final inside = <int>{};
  for (final i in d.regular) {
    final n = int.tryParse(i.number?.trim() ?? '');
    for (final m in _several.allMatches(i.name)) {
      final from = int.parse(m[1]!), to = int.parse(m[2]!);
      if (from != n || to - from >= 100) continue;
      inside.addAll([for (var k = from + 1; k <= to; k++) k]);
    }
  }
  return [
    for (final n in missingIssueNumbers(d.regular))
      if (!inside.contains(n)) n,
  ];
}

/// How a series' list of files can be sorted, and the columns it can have.
enum IssueSort { number, title, file, date, pages, status, size, kind, added }

/// The columns that can be left out, in the order of the menu, and their names.
const fileColumns = {
  IssueSort.title: 'Title',
  IssueSort.date: 'Cover date',
  IssueSort.pages: 'Pages',
  IssueSort.size: 'Size',
  IssueSort.kind: 'Kind',
  IssueSort.added: 'Added',
  IssueSort.status: 'Status',
};

/// [columns] are the chosen ones, the first the most wanted: where they don't
/// all fit, the last are left out.
typedef FilesLook = ({List<IssueSort> columns, IssueSort sort, bool ascending});

const _columnsKey = 'mac_files_columns';
const _sortKey = 'mac_files_sort';

class FilesLookNotifier extends Notifier<FilesLook> {
  static const _columns = [
    IssueSort.status,
    IssueSort.date,
    IssueSort.pages,
    IssueSort.title,
  ];

  @override
  FilesLook build() {
    final prefs = ref.watch(sharedPrefsProvider);
    final all = IssueSort.values.asNameMap();
    final columns = prefs.getStringList(_columnsKey);
    final sort = prefs.getStringList(_sortKey);
    return (
      columns: columns == null
          ? _columns
          : [
              for (final name in columns)
                ?(fileColumns.containsKey(all[name]) ? all[name] : null),
            ],
      sort: all[sort?.firstOrNull] ?? IssueSort.number,
      ascending: sort?.lastOrNull != 'desc',
    );
  }

  void sortBy(IssueSort sort) => _save((
        columns: state.columns,
        sort: sort,
        ascending: sort == state.sort ? !state.ascending : true,
      ));

  /// The one just picked gets its room before the others.
  void toggle(IssueSort column) {
    final off = state.columns.contains(column);
    // Not sorted by what isn't there to see.
    final lost = off && state.sort == column;
    _save((
      columns: [
        if (!off) column,
        for (final c in state.columns)
          if (c != column) c,
      ],
      sort: lost ? IssueSort.number : state.sort,
      ascending: lost || state.ascending,
    ));
  }

  void _save(FilesLook look) {
    state = look;
    ref.read(sharedPrefsProvider)
      ..setStringList(_columnsKey, [for (final c in look.columns) c.name])
      ..setStringList(
          _sortKey, [look.sort.name, look.ascending ? 'asc' : 'desc']);
  }
}

final filesLookProvider =
    NotifierProvider<FilesLookNotifier, FilesLook>(FilesLookNotifier.new);

/// The series with a New label on their shelf: added in the last two weeks and
/// not read yet. Not those that came with the library itself, or every cover of
/// a new library would have one.
final newSeriesProvider = Provider<Set<String>>((ref) {
  final all = ref.watch(allSeriesProvider);
  if (all.isEmpty) return const {};
  final first = all
      .map((s) => s.createdAt)
      .reduce((a, b) => a.isBefore(b) ? a : b)
      .add(const Duration(days: 1));
  return {
    for (final s in all)
      if (s.isNew && s.createdAt.isAfter(first)) s.id,
  };
});
