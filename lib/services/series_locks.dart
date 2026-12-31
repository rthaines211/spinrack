import 'dart:convert';

import '../models/series.dart';

/// What a lock rule looks at.
enum LockBy { publisher, genre, collection }

/// Locks every series of a publisher, in a genre, or in a collection.
class LockRule {
  final LockBy by;

  /// The publisher's, genre's or collection's name, as shown.
  final String name;

  /// A collection's id on its server.
  final int? collectionId;

  /// The series a collection held when the server last said. Collections
  /// aren't in the mirror, so this is what locks them offline.
  final Set<String> members;

  const LockRule(this.by, this.name,
      {this.collectionId, this.members = const {}});

  bool sameAs(LockRule o) =>
      by == o.by &&
      (by == LockBy.collection
          ? collectionId == o.collectionId
          : by == LockBy.publisher
              ? _publisherKey(name) == _publisherKey(o.name)
              : _key(name) == _key(o.name));

  bool covers(Series s) => switch (by) {
        LockBy.publisher => _publisherKey(s.publisher ?? '') == _publisherKey(name),
        LockBy.genre => s.genres.any((g) => _key(g) == _key(name)),
        LockBy.collection => members.contains(s.id),
      };

  LockRule withMembers(Set<String> members) =>
      LockRule(by, name, collectionId: collectionId, members: members);

  Map<String, dynamic> toJson() => {
        'by': by.name,
        'name': name,
        if (collectionId != null) 'collection_id': collectionId,
        if (members.isNotEmpty) 'members': members.toList(),
      };

  static LockRule? fromJson(Map<String, dynamic> j) {
    final by = LockBy.values.asNameMap()[j['by']];
    if (by == null) return null;
    return LockRule(by, j['name'] as String? ?? '',
        collectionId: j['collection_id'] as int?,
        members: {...(j['members'] as List? ?? const []).cast<String>()});
  }

  static String _key(String s) => s.trim().toLowerCase();

  static final _companyWords = RegExp(
      r'(?<=\S)(?:\s+(?:comics?|comix|books|media|press|publi(?:shing|cations)|'
      r'entertainment|studios?|productions|communications|worldwide|group|'
      r'upshot|usa|america|inc|llc|ltd|&))+$');

  /// One key for the ways a publisher's name is written. LCS changes a name to
  /// its usual spelling ("VIZ Media" to "Viz"), and a lock made before that has
  /// to hold. Two publishers that share a key are both locked: that is seen,
  /// and one that opened wouldn't be.
  static String _publisherKey(String s) => _key(s)
      .replaceAll(RegExp(r"[.,!']"), '')
      .replaceAll(RegExp(r'\band\b'), '&')
      .replaceFirst(_companyWords, '')
      .replaceAll(RegExp(r'\s+'), '');
}

/// Which of a source's series are locked: by hand, or by a rule.
class SeriesLocks {
  /// Locked by hand.
  final Set<String> ids;

  /// Let out by hand though a rule covers them.
  final Set<String> except;
  final List<LockRule> rules;

  /// The series the rules covered when the library was last read, so a
  /// launch hides them before its first read lands.
  final Set<String> matched;

  const SeriesLocks(
      {this.ids = const {},
      this.except = const {},
      this.rules = const [],
      this.matched = const {}});

  bool get isEmpty => ids.isEmpty && rules.isEmpty;

  /// Whether [s] is locked.
  bool covers(Series s) =>
      ids.contains(s.id) ||
      (!except.contains(s.id) && rules.any((r) => r.covers(s)));

  /// The first rule that locks [s], for saying why it is locked.
  LockRule? ruleFor(Series s) =>
      except.contains(s.id) || ids.contains(s.id)
          ? null
          : rules.where((r) => r.covers(s)).firstOrNull;

  /// The locked ids, from [library] when it has been read.
  Set<String> lockedIn(Iterable<Series>? library) => library == null
      ? {...ids, ...matched.difference(except)}
      : {
          ...ids,
          for (final s in library)
            if (covers(s)) s.id,
        };

  /// [s] locked, or let out, by hand.
  SeriesLocks withSeries(Series s, {required bool locked}) {
    final byRule = rules.any((r) => r.covers(s));
    return copyWith(
      // A rule that covers it already locks it: only the exception goes.
      ids: locked && !byRule ? {...ids, s.id} : ids.difference({s.id}),
      except: !locked && byRule
          ? {...except, s.id}
          : except.difference({s.id}),
    );
  }

  SeriesLocks withRule(LockRule rule) => rules.any(rule.sameAs)
      ? this
      : copyWith(rules: [...rules, rule]);

  SeriesLocks withoutRule(LockRule rule) =>
      copyWith(rules: [...rules.where((r) => !r.sameAs(rule))]);

  /// The same locks after series got other ids ([ids]: old to new).
  SeriesLocks moved(Map<String, String> ids) {
    Set<String> now(Set<String> all) => {for (final id in all) ids[id] ?? id};
    return SeriesLocks(
      ids: now(this.ids),
      except: now(except),
      rules: [for (final r in rules) r.withMembers(now(r.members))],
      matched: now(matched),
    );
  }

  SeriesLocks copyWith(
          {Set<String>? ids,
          Set<String>? except,
          List<LockRule>? rules,
          Set<String>? matched}) =>
      SeriesLocks(
          ids: ids ?? this.ids,
          except: except ?? this.except,
          rules: rules ?? this.rules,
          matched: matched ?? this.matched);

  String encode() => jsonEncode({
        'ids': ids.toList(),
        'except': except.toList(),
        'rules': [for (final r in rules) r.toJson()],
        'matched': matched.toList(),
      });

  static SeriesLocks decode(String? raw) {
    if (raw == null) return const SeriesLocks();
    final j = jsonDecode(raw) as Map<String, dynamic>;
    Set<String> strings(String key) =>
        {...(j[key] as List? ?? const []).cast<String>()};
    return SeriesLocks(
      ids: strings('ids'),
      except: strings('except'),
      rules: [
        for (final r in (j['rules'] as List? ?? const []))
          ?LockRule.fromJson(r as Map<String, dynamic>),
      ],
      matched: strings('matched'),
    );
  }
}

/// [shown] with what is hidden in [all] put back where it was: saving a list
/// that a locked page showed only in part must not drop the rest.
List<String> withHidden(List<String> shown, List<String> all,
    bool Function(String id) isHidden) {
  final out = [...shown];
  for (final (i, id) in all.indexed) {
    if (!isHidden(id) || out.contains(id)) continue;
    // After the nearest one before it that is still in the list.
    var at = 0;
    for (var j = i - 1; j >= 0; j--) {
      final k = out.indexOf(all[j]);
      if (k >= 0) {
        at = k + 1;
        break;
      }
    }
    out.insert(at, id);
  }
  return out;
}
