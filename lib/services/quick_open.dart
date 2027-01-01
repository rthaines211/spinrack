import '../config/sort_title.dart';
import 'library_search.dart' show foldText;

/// What Quick Open can go to. In this order when they fit as well.
enum QuickKind { series, collection, smartList, page }

/// One of them: [id] says which, [line] what tells it from others of its name.
class QuickPlace {
  final QuickKind kind;
  final String id, name, line;

  /// When a series was last read.
  final DateTime? lastRead;
  const QuickPlace(this.kind, this.id, this.name,
      {this.line = '', this.lastRead});
}

final _article = RegExp(r'^(?:the|a|an) ');

/// How well [name] fits what was [typed], 0 the best: the whole name, its
/// beginning (with or without The), the beginnings of its words in order
/// ("ba ye" is Batman: Year One), its first letters ("asm"), or anywhere in it.
/// Null when it doesn't.
int? quickRank(String name, String typed) {
  final forms = {foldText(name), foldText(name, joined: true)};
  final asked = {foldText(typed), foldText(typed, joined: true)}..remove('');
  int? best;
  for (final t in asked) {
    for (final n in forms) {
      final bare = n.replaceFirst(_article, '');
      final words = n.split(' ');
      final rank = n == t || bare == t
          ? 0
          : n.startsWith(t) || bare.startsWith(t)
              ? 1
              : _inOrder(words, t.split(' '))
                  ? 2
                  : t.length > 1 &&
                          (words.map(_first).join().startsWith(t) ||
                              bare.split(' ').map(_first).join().startsWith(t))
                      ? 3
                      : n.contains(t)
                          ? 4
                          : null;
      if (rank != null && (best == null || rank < best)) best = rank;
    }
  }
  return best;
}

String _first(String word) => word.isEmpty ? '' : word.substring(0, 1);

bool _inOrder(List<String> words, List<String> typed) {
  var at = 0;
  for (final w in words) {
    if (at < typed.length && w.startsWith(typed[at])) at++;
  }
  return at == typed.length;
}

/// The best [limit] of [all] for what was [typed]. Nothing typed: the series
/// read last, then the pages.
List<QuickPlace> quickPlaces(List<QuickPlace> all, String typed,
    {int limit = 12}) {
  int recent(QuickPlace a, QuickPlace b) =>
      (b.lastRead?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.lastRead?.millisecondsSinceEpoch ?? 0);
  if (foldText(typed).isEmpty) {
    final read = [for (final p in all) if (p.lastRead != null) p]..sort(recent);
    return [
      ...read.take(6),
      for (final p in all) if (p.kind == QuickKind.page) p,
    ].take(limit).toList();
  }
  final found = [
    for (final p in all)
      if (quickRank(p.name, typed) case final rank?) (rank, p),
  ]..sort((a, b) {
      var c = a.$1.compareTo(b.$1);
      if (c == 0) c = a.$2.kind.index.compareTo(b.$2.kind.index);
      if (c == 0) c = recent(a.$2, b.$2);
      return c == 0 ? compareTitles(a.$2.name, b.$2.name) : c;
    });
  return [for (final (_, p) in found.take(limit)) p];
}
