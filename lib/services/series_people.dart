import '../models/creator.dart';
import 'mirror/library_view.dart' show splitCreators;

/// Someone credited on a series, once, with everything they did. [id] is 0
/// where only a name is known.
typedef SeriesPerson = ({int id, String name, List<String> roles});

/// Everyone [creators] credits, in order; with none, the [writer] and
/// [penciller] a series has from its files.
List<SeriesPerson> seriesPeople(
    List<Creator> creators, String? writer, String? penciller) {
  final all = creators.isNotEmpty
      ? creators
      : [
          if ((writer ?? '').isNotEmpty) Creator(name: writer!, role: 'writer'),
          if ((penciller ?? '').isNotEmpty)
            Creator(name: penciller!, role: 'artist'),
        ];
  final people = <String, SeriesPerson>{};
  for (final c in all) {
    // Older metadata puts several people in one entry.
    final names = splitCreators(c.name);
    for (final name in names.isEmpty ? [c.name] : names) {
      if (name.trim().isEmpty) continue;
      final p = people.putIfAbsent(
          name.toLowerCase(), () => (id: c.id, name: name, roles: []));
      for (final r in c.role.split(',')) {
        final role = r.trim().toLowerCase();
        if (role.isNotEmpty && !p.roles.contains(role)) p.roles.add(role);
      }
    }
  }
  return people.values.toList();
}

const _credits = {
  'writer': 'Written by',
  'artist': 'Art by',
  'penciler': 'Art by',
  'penciller': 'Art by',
  'inker': 'Inks by',
  'colorist': 'Colors by',
  'letterer': 'Letters by',
  'cover': 'Covers by',
  'cover artist': 'Covers by',
  'editor': 'Edited by',
  'translator': 'Translated by',
};

const writtenBy = 'Written by', artBy = 'Art by';

/// [people] under what they did, writers first; the rest under "Also by".
Map<String, List<SeriesPerson>> creditLines(List<SeriesPerson> people) {
  final lines = <String, List<SeriesPerson>>{
    for (final label in _credits.values) label: [],
    'Also by': [],
  };
  for (final p in people) {
    final labels = {for (final r in p.roles) ?_credits[r]};
    for (final label in labels.isEmpty ? const {'Also by'} : labels) {
      lines[label]!.add(p);
    }
  }
  return lines..removeWhere((_, who) => who.isEmpty);
}
