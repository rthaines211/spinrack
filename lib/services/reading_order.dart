import '../models/series.dart';

/// What to call an annual: "Annual 3", "2024 Annual", or just "Annual".
/// LCS lists specials here too, which are called what they are: "Giant-Size 1",
/// "80-Page Giant 1", "Special 1".
String annualNameOf(String fileName, String? number) {
  final n = (number ?? '').trim();
  final special = _specialKind(fileName);
  if (special != null) return n.isEmpty ? special : '$special $n';
  final year = RegExp(r'\b((?:19|20)\d\d) annual\b', caseSensitive: false)
      .firstMatch(fileName)
      ?.group(1);
  if (year != null) {
    return n.isEmpty || n == '1' || n == year ? '$year Annual' : '$year Annual $n';
  }
  return n.isEmpty ? 'Annual' : 'Annual $n';
}

final _annual = RegExp(r'\bannual\b', caseSensitive: false);

final _giant = RegExp(
    r'\b(?:(giant|king)[- ]?sized?|(\d{2,3})[- ]page(?:[- ]super)?[- ](giant|spectacular)s?)\b',
    caseSensitive: false);

// Right before the number or the end: "Superman 2 - The Special Day" isn't one.
final _special =
    RegExp(r'\bspecials?\s*(?:#?\d|\(|\.\w+$|$)', caseSensitive: false);

/// "Giant-Size", "80-Page Giant" or "Special", or null for an annual. LCS says
/// which comics are either (withoutKind in its server/annuals.go).
String? _specialKind(String fileName) {
  final name = fileName.split('/').last;
  if (_annual.hasMatch(name)) return null;
  final m = _giant.firstMatch(name);
  if (m == null) return _special.hasMatch(name) ? 'Special' : null;
  String capital(String s) => s[0].toUpperCase() + s.substring(1).toLowerCase();
  return m[1] != null
      ? '${capital(m[1]!)}-Size'
      : '${m[2]}-Page ${capital(m[3]!)}';
}

/// Whether a file's own name says it is an annual.
bool isAnnualFile(String fileName) => _annual.hasMatch(fileName.split('/').last);

/// "Batman #4" or, for an annual's file, "Batman Annual 4". Just [series]
/// without a number. A series named for its annuals keeps the number.
String issueTitle(String series, String? number, {String fileName = ''}) {
  final n = (number ?? '').trim();
  if (isAnnualFile(fileName) && !_annual.hasMatch(series)) {
    return '$series ${annualNameOf(fileName, n)}';
  }
  return n.isEmpty ? series : '$series #$n';
}

bool _looksAnnual(SeriesIssue i) {
  if (i.annual) return true;
  final format = (i.format ?? '').trim().toLowerCase();
  if (format.isNotEmpty) return format == 'annual';
  return isAnnualFile(i.name);
}

/// A series' regular issues, then its annuals, marked and named. LCS says
/// which are annuals; elsewhere the format or the file name does. A series
/// that is only annuals stays as it is: there is nothing to set them apart
/// from.
List<SeriesIssue> groupAnnuals(List<SeriesIssue> issues) {
  final annuals = issues.where(_looksAnnual).toList();
  if (annuals.isEmpty) return issues;
  if (annuals.length == issues.length) {
    return [for (final i in issues) i.annual ? i.copyWith(annual: false) : i];
  }
  final names = [for (final i in annuals) annualNameOf(i.name, i.number)];
  // Annuals often restart at 1 every year: the year tells those apart.
  String name(int k) {
    final year = _yearMonth(annuals[k].coverDate).split('-').first;
    return names.where((n) => n == names[k]).length > 1 && year.isNotEmpty
        ? '$year ${_specialKind(annuals[k].name) ?? 'Annual'}'
        : names[k];
  }

  return [
    for (final i in issues)
      if (!_looksAnnual(i)) i,
    for (final (k, i) in annuals.indexed)
      i.copyWith(annual: true, annualName: name(k)),
  ];
}

/// "2016-08", "2016" when only the year is known, or ''.
String _yearMonth(String? date) {
  final m = RegExp(r'^(\d{4})(?:-(\d\d))?').firstMatch((date ?? '').trim());
  if (m == null) return '';
  final month = int.tryParse(m[2] ?? '') ?? 0;
  return month >= 1 && month <= 12 ? '${m[1]}-${m[2]}' : m[1]!;
}

/// Puts a series' annuals where they are read: after the issue the user
/// picked, else after the last regular issue of the month they came out, else
/// after the last regular issue. LCS has the same rule (ReadingOrder in
/// server/annuals.go, which shares test/fixtures/reading_order.json): change
/// both together.
List<SeriesIssue> readingOrder(List<SeriesIssue> issues) {
  final regular = <SeriesIssue>[], annuals = <SeriesIssue>[];
  final at = <String, int>{};
  var lastDated = -1;
  for (final i in issues) {
    if (i.annual) {
      annuals.add(i);
      continue;
    }
    at[i.id] = regular.length;
    if (_yearMonth(i.coverDate).length > 4) lastDated = regular.length;
    regular.add(i);
  }
  if (annuals.isEmpty) return issues;
  final end = regular.length - 1;
  final slots = <int, List<SeriesIssue>>{}; // -1 = before all of them
  for (final a in annuals) {
    var slot = end;
    final month = _yearMonth(a.coverDate), after = a.readAfter ?? '';
    if (at[after] case final picked?) {
      slot = picked;
    } else if (after.isEmpty && month.length > 4 && lastDated >= 0) {
      slot = -1;
      for (final (i, r) in regular.indexed) {
        final d = _yearMonth(r.coverDate);
        if (d.length > 4 && d.compareTo(month) <= 0) slot = i;
      }
      // Newer issues may not have their date yet.
      if (slot == lastDated) slot = end;
    }
    // By date within a slot; List.sort isn't stable, so insert in place.
    final group = slots.putIfAbsent(slot, () => []);
    var k = group.length;
    while (k > 0 &&
        month.isNotEmpty &&
        _yearMonth(group[k - 1].coverDate).compareTo(month) > 0) {
      k--;
    }
    group.insert(k, a);
  }
  return [
    ...?slots[-1],
    for (final (i, r) in regular.indexed) ...[r, ...?slots[i]],
  ];
}

/// The issue to read next: the first one in reading order that isn't read.
/// An annual the user has read past waits until the rest is done, so it
/// doesn't call them back from issue 50 to issue 8.
SeriesIssue? nextUnreadOf(List<SeriesIssue> issues) {
  final order = readingOrder(issues);
  final lastRead =
      order.lastIndexWhere((i) => !i.annual && i.status == 'completed');
  SeriesIssue? passed;
  for (final (k, i) in order.indexed) {
    if (i.status == 'completed') continue;
    if (i.annual && i.status != 'in_progress' && k < lastRead) {
      passed ??= i;
      continue;
    }
    return i;
  }
  return passed;
}
