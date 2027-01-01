import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import '../config/plain_letters.dart';
import '../models/series.dart';
import 'reading_order.dart';

/// The words of one comic that search looks in, as the mirror keeps them.
class IssueText {
  final String id;
  final String seriesId;
  final int position;
  final String? number;
  final String? title;

  /// The file's name, for a comic with neither a number nor a title.
  final String name;

  /// Writer and penciller, as ComicInfo.xml writes them.
  final String people;

  /// The series the comic says it is in, where its file name says another.
  final String? ownSeries;

  /// Shown among its series' annuals: [number] is the annual's.
  final bool annual;

  const IssueText({
    required this.id,
    required this.seriesId,
    required this.position,
    this.number,
    this.title,
    this.name = '',
    this.people = '',
    this.ownSeries,
    this.annual = false,
  });

  /// "#3 · The Lamp", with what there is of it.
  String get label => [
        if (annual)
          annualNameOf(name, number)
        else if (number?.isNotEmpty ?? false)
          '#$number',
        if (title?.isNotEmpty ?? false) title!,
      ].join(' · ');
}

/// What a search found.
class LibraryMatches {
  final Set<String> seriesIds;

  /// Comics that match by what they say themselves; one that matches only
  /// because its series does isn't here. At most [LibrarySearch.maxIssues].
  final List<IssueText> issues;

  /// Every series with such a comic, and the best one in it.
  final Map<String, IssueText> inIssues;

  /// Nothing matched as typed: these are spelled nearly like it.
  final bool close;

  const LibraryMatches(
      {this.seriesIds = const {},
      this.issues = const [],
      this.inIssues = const {},
      this.close = false});

  /// Whether a series is found, by itself or by a comic in it.
  bool has(String seriesId) =>
      seriesIds.contains(seriesId) || inIssues.containsKey(seriesId);

  bool get isEmpty => seriesIds.isEmpty && issues.isEmpty;
}

/// [text] as plain words with one space between them: no capitals, accents or
/// punctuation. Letters of other scripts stay. [joined] says what a hyphen or
/// a point does: "X-Men" is "xmen" joined, else "x men".
String foldText(String text, {bool joined = false}) {
  final out = StringBuffer();
  var gap = false, any = false;
  void put(String s) {
    if (gap && any) out.write(' ');
    gap = false;
    any = true;
    out.write(s);
  }

  for (final c in text.toLowerCase().codeUnits) {
    if (c >= 0x61 && c <= 0x7a || c >= 0x30 && c <= 0x39) {
      put(String.fromCharCode(c));
    } else if (c == 0x27 || c == 0x2019 || c == 0x2018 || c == 0x60) {
      // An apostrophe: "Don't" is one word.
    } else if (c >= 0x300 && c <= 0x36f) {
      // An accent written apart from its letter.
    } else if (c == 0x26) {
      gap = true;
      put('and');
      gap = true;
    } else if (c == 0x2d || c == 0x2e || c >= 0x2010 && c <= 0x2015) {
      if (!joined) gap = true;
    } else if (c < 0xc0 ||
        c == 0xd7 ||
        c == 0xf7 ||
        c >= 0x2000 && c <= 0x206f ||
        c >= 0x3000 && c <= 0x303f ||
        c >= 0xff00 && c <= 0xff0f) {
      gap = true;
    } else {
      put(plainLetter(c) ?? String.fromCharCode(c));
    }
  }
  return out.toString();
}

/// Several texts to look in at once: every word has a space before and after
/// it, and a line break keeps a phrase from running into the next text.
String _hay(Iterable<String?> texts) {
  final out = StringBuffer();
  for (final t in texts) {
    if (t == null || t.isEmpty) continue;
    final loose = foldText(t);
    if (loose.isEmpty) continue;
    out.write(' $loose \n');
    if (t.contains(_joints)) {
      final joined = foldText(t, joined: true);
      if (joined != loose) out.write(' $joined \n');
    }
  }
  return out.toString();
}

final _joints = RegExp('[-.\u2010-\u2015]');
final _comicVineId = RegExp(r'\s*\[\d+\]');
final _brackets = RegExp(r'\([^)]*\)|\[[^\]]*\]');
final _extension =
    RegExp(r'\.(cbz|cbr|cb7|cbt|zip|rar|pdf|epub)$', caseSensitive: false);
final _numeric = RegExp(r'^\d+(\.\d+)?$');

/// "#007" and "7" are the same issue.
String _number(String s) {
  final n = s.trim().toLowerCase();
  final start = n.startsWith('#') ? 1 : 0;
  return n.substring(start).replaceFirst(RegExp(r'^0+(?=\d)'), '');
}

/// Words that may be missing or extra: "the batman" finds Batman.
const _small = {'the', 'a', 'an', 'and', 'of'};

class _Term {
  /// How the word can be written: "x men" and "xmen" for "x-men".
  final Set<String> forms;
  final String number;
  final bool numeric;

  /// What [inName] and [startsIn] look for, made once: they are asked for
  /// every comic there is.
  final List<String> _named, _starts;
  _Term(this.forms, this.number, this.numeric)
      : _named = [for (final f in forms) numeric || f.length == 1 ? ' $f' : f],
        _starts = [for (final f in forms) numeric ? ' $f ' : ' $f'];

  static _Term? of(String typed) {
    final forms = {foldText(typed), foldText(typed, joined: true)}..remove('');
    if (forms.isEmpty) return null;
    final number = _number(typed);
    return _Term(forms, number, _numeric.hasMatch(number));
  }

  bool get small => forms.every(_small.contains);

  /// In a series name anywhere, as the search always did. A number, or one
  /// letter, only at the start of a word.
  bool inName(String hay) => _named.any(hay.contains);

  /// At the start of a word: people, publishers, titles.
  bool startsIn(String hay) => _starts.any(hay.contains);

  bool isNumber(String issue) => issue.isNotEmpty && issue == number;
}

class _SeriesEntry {
  final Series series;
  final String raw;
  final String name;

  /// People, publisher and year.
  final String about;
  _SeriesEntry(this.series)
      : raw = series.name.toLowerCase(),
        name = _hay([series.name]),
        about = _hay([
          series.publisher,
          series.writer?.replaceAll(_comicVineId, ''),
          series.penciller?.replaceAll(_comicVineId, ''),
          for (final c in series.creators) c.name,
          '${series.year ?? ''}',
          '${series.startYear ?? ''}',
        ]);

  bool has(_Term t) => t.inName(name) || t.startsIn(about);
}

class _IssueEntry {
  final IssueText issue;
  final String title;

  /// The title, the people, and what else names it.
  final String own;
  final String number;
  _IssueEntry(this.issue)
      : title = _hay([issue.title]),
        number = _number(issue.number ?? ''),
        own = _hay([
          issue.title,
          issue.people.replaceAll(_comicVineId, ''),
          issue.ownSeries,
          if ((issue.number ?? '').isEmpty && (issue.title ?? '').isEmpty)
            issue.name.replaceFirst(_extension, '').replaceAll(_brackets, ' '),
        ]);

  bool has(_Term t) => t.isNumber(number) || t.startsIn(own);
}

/// The issues of one series, in its order.
class _Issues {
  final List<_IssueEntry> list;

  /// What all of them say about themselves, their titles, and their numbers: a
  /// word that isn't here is in none of them.
  final String own, titles;
  final Set<String> numbers;
  _Issues(this.list)
      : own = _each(list.map((i) => i.own)),
        titles = _each(list.map((i) => i.title)),
        numbers = {for (final i in list) i.number};

  /// Twenty issues by the same writer say so once.
  static String _each(Iterable<String> texts) => texts
      .expand((t) => t.split('\n'))
      .where((t) => t.isNotEmpty)
      .toSet()
      .map((t) => '$t\n')
      .join();

  bool mayHave(_Term t) => numbers.contains(t.number) || t.startsIn(own);
}

/// The issues of a library, made ready once and searched on every key.
class IssueIndex {
  final Map<String, _Issues> _bySeries;

  /// Every word in them there is to misspell.
  final Map<String, int> _words;

  IssueIndex._(this._bySeries)
      : _words = _wordsOf(_bySeries.values.map((i) => i.own));

  factory IssueIndex(List<IssueText> issues) {
    final of = <String, List<_IssueEntry>>{};
    for (final i in issues) {
      (of[i.seriesId] ??= []).add(_IssueEntry(i));
    }
    return IssueIndex._({
      for (final MapEntry(:key, :value) in of.entries)
        key: _Issues(value
          ..sort((a, b) => a.issue.position.compareTo(b.issue.position))),
    });
  }

  /// Off the UI isolate: 200,000 comics take seconds, and letters are typed
  /// meanwhile. [rows] is what `MirrorDatabase.watchIssueTexts` gives.
  static FutureOr<IssueIndex> of(List<IssueTexts> rows) => rows.length < 200
      ? IssueIndex([for (final r in rows) ...r.issues])
      : Isolate.run(() => IssueIndex([for (final r in rows) ...r.issues]));
}

/// The issues of one series as the mirror hands them over: still JSON, so that
/// taking it apart isn't the UI isolate's work.
class IssueTexts {
  final String seriesId;

  /// A list per issue: id, position, number, annual, title, name, writer,
  /// penciller, own series.
  final String json;
  const IssueTexts(this.seriesId, this.json);

  List<IssueText> get issues => [
        for (final i in (jsonDecode(json) as List).cast<List<dynamic>>())
          IssueText(
            id: i[0] as String,
            seriesId: seriesId,
            position: i[1] as int,
            number: i[2]?.toString(),
            annual: i[3] == 1,
            title: i[4] as String?,
            name: i[5] as String? ?? '',
            people: [?i[6] as String?, ?i[7] as String?].join(', '),
            ownSeries: i[8] as String?,
          ),
      ];
}

/// The words of [texts] that a typed one can be a slip away from, each with
/// the letters it has.
Map<String, int> _wordsOf(Iterable<String> texts) => {
      // The same publisher or writer is in thousands of them.
      for (final line in {for (final t in texts) ...t.split('\n')})
        for (final w in line.split(' '))
          if (w.length >= 3 && !_numeric.hasMatch(w)) w: _letters(w),
    };

/// Which letters [word] has, as bits.
int _letters(String word) {
  var out = 0;
  for (final c in word.codeUnits) {
    out |= 1 << (c % 61);
  }
  return out;
}

/// Search over the series it is given, and the issues *of those series*: what
/// a locked series holds is never looked at, so leave those out of [series].
class LibrarySearch {
  static const maxIssues = 50;

  final List<_SeriesEntry> _series;
  final IssueIndex? _index;

  /// [index] is null while the issues are still being read.
  LibrarySearch(Iterable<Series> series, this._index)
      : _series = [for (final s in series) _SeriesEntry(s)];

  LibrarySearch._(this._series, this._index);

  /// The same series with their issues now read.
  LibrarySearch withIssues(IssueIndex? index) {
    if (identical(index, _index)) return this;
    final out = LibrarySearch._(_series, index);
    // Made now rather than at the next letter typed.
    if (index != null) {
      out
        .._byName
        .._words;
    }
    return out;
  }

  /// What [query] finds among the series [where] lets through; [issueWhere]
  /// narrows the issues further. Every word has to be found, in any order.
  LibraryMatches find(String query,
      {bool Function(Series)? where, bool Function(String id)? issueWhere}) {
    final typed = query.trim();
    if (typed.isEmpty) return const LibraryMatches();
    var terms = [
      for (final w in typed.split(RegExp(r'\s+'))) ?_Term.of(w),
    ];
    if (terms.any((t) => !t.small)) {
      terms = [for (final t in terms) if (!t.small) t];
    }
    final among = where == null
        ? _series
        : [for (final s in _series) if (where(s.series)) s];

    final found = _match(typed.toLowerCase(), terms, among, issueWhere);
    if (!found.isEmpty || _index == null) return found;
    final near = _nearly(terms);
    if (near == null) return found;
    final close = _match(null, near, among, issueWhere);
    return close.isEmpty
        ? found
        : LibraryMatches(
            seriesIds: close.seriesIds,
            issues: close.issues,
            inIssues: close.inIssues,
            close: true);
  }

  LibraryMatches _match(String? raw, List<_Term> terms,
      List<_SeriesEntry> among, bool Function(String id)? issueWhere) {
    final ids = <String>{};
    // Per series, the words it leaves for the issue itself to have.
    final left = <String, List<_Term>>{};
    for (final s in among) {
      final missing = [for (final t in terms) if (!s.has(t)) t];
      if (raw != null && s.raw.contains(raw) ||
          terms.isNotEmpty && missing.isEmpty) {
        ids.add(s.series.id);
      } else if (terms.isNotEmpty) {
        left[s.series.id] = missing;
      }
    }

    // Titles first, then a number asked for, then people. By the name of the
    // series and its own order, so that nothing has to be sorted: one letter
    // can be in every comic there is.
    final hits = [<IssueText>[], <IssueText>[], <IssueText>[]];
    final inIssues = <String, IssueText>{};
    final index = _index?._bySeries ?? const <String, _Issues>{};
    for (final id in _byName) {
      final missing = left[id];
      final issues = index[id];
      if (missing == null || issues == null) continue;
      if (!missing.every(issues.mayHave)) continue;
      // The best that one of them can be.
      final top = terms.every((t) => t.startsIn(issues.titles))
          ? 0
          : missing.any((t) => issues.numbers.contains(t.number))
              ? 1
              : 2;
      var best = hits.length;
      for (final i in issues.list) {
        if (!missing.every(i.has)) continue;
        if (issueWhere != null && !issueWhere(i.issue.id)) continue;
        final rank = terms.every((t) => t.startsIn(i.title))
            ? 0
            : missing.any((t) => t.isNumber(i.number))
                ? 1
                : 2;
        if (rank < best) {
          best = rank;
          inIssues[id] = i.issue;
        }
        if (hits[rank].length < maxIssues) hits[rank].add(i.issue);
        // Nothing more to learn from the rest.
        if (best == top && hits.skip(top).every((h) => h.length == maxIssues)) {
          break;
        }
      }
    }
    return LibraryMatches(
        seriesIds: ids,
        inIssues: inIssues,
        issues: hits.expand((h) => h).take(maxIssues).toList());
  }

  /// The series' ids in the order of their names.
  late final List<String> _byName = [
    for (final s in [..._series]..sort((a, b) => a.raw.compareTo(b.raw)))
      s.series.id,
  ];

  /// The words of the series themselves; the index has the issues'. A locked
  /// series' are among those: they lead nowhere, because only the series here
  /// are searched for them.
  late final _words =
      _wordsOf(_series.expand((s) => [s.name, s.about]));

  /// [terms] with the words that are a slip away from them: one for a word of
  /// four letters, two from eight. Null when none is.
  List<_Term>? _nearly(List<_Term> terms) {
    var changed = false;
    final out = <_Term>[];
    for (final t in terms) {
      final near = <String>{};
      for (final f in t.forms) {
        if (t.numeric || f.length < 4 || f.contains(' ')) continue;
        final slips = f.length < 8 ? 1 : 2;
        final letters = _letters(f);
        for (final words in [_words, _index!._words]) {
          words.forEach((w, has) {
            // More letters it lacks than there can be slips: no need to look.
            if (!_fewBits(letters & ~has, slips)) return;
            if (_near(f, w, slips)) near.add(w);
          });
        }
      }
      changed |= near.isNotEmpty;
      out.add(_Term({...t.forms, ...near}, t.number, t.numeric));
    }
    return changed ? out : null;
  }
}

/// Whether at most [n] bits of [bits] are set.
bool _fewBits(int bits, int n) {
  for (; bits != 0; bits &= bits - 1) {
    if (n-- == 0) return false;
  }
  return true;
}

/// Whether [typed] is at most [slips] letters missing, extra, wrong or
/// swapped away from [word], or from its beginning while it is being typed.
bool _near(String typed, String word, int slips) {
  if (word.length < typed.length - slips) return false;
  final n = typed.length, m = min(word.length, typed.length + slips);
  var before = List.filled(m + 1, 0), last = List.generate(m + 1, (j) => j);
  for (var i = 1; i <= n; i++) {
    final row = List.filled(m + 1, i);
    var least = i;
    for (var j = 1; j <= m; j++) {
      final same = typed.codeUnitAt(i - 1) == word.codeUnitAt(j - 1);
      var d = min(min(last[j], row[j - 1]) + 1, last[j - 1] + (same ? 0 : 1));
      if (i > 1 &&
          j > 1 &&
          typed.codeUnitAt(i - 1) == word.codeUnitAt(j - 2) &&
          typed.codeUnitAt(i - 2) == word.codeUnitAt(j - 1)) {
        d = min(d, before[j - 2] + 1);
      }
      row[j] = d;
      if (d < least) least = d;
    }
    if (least > slips) return false;
    before = last;
    last = row;
  }
  // The word may go on: its first letters are what has been typed so far.
  return last.skip(max(0, n - slips)).any((d) => d <= slips);
}
