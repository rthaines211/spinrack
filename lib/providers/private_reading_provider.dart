import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/device_lock.dart';
import 'providers.dart';
import 'source_provider.dart';

const _alwaysKey = 'private_reading';

/// Where a source's comics were left, read privately (JSON, comic id to page).
/// On this device only; goes when the source is forgotten.
String privatePlacesKey(String sourceId) => 'private_places_$sourceId';

/// The pages bookmarked while reading privately (JSON, comic id to pages).
/// Kept and forgotten like the places.
String privateMarksKey(String sourceId) => 'private_bookmarks_$sourceId';

@immutable
class PrivateReading {
  /// Every comic opens privately.
  final bool always;

  /// The page each comic was left on, for this source.
  final Map<String, int> places;

  /// The pages bookmarked privately, for this source. Shown only in the comic
  /// itself, while it is read privately.
  final Map<String, List<int>> marks;
  const PrivateReading(
      {this.always = false, this.places = const {}, this.marks = const {}});

  /// The comics something is kept about.
  int get kept => {...places.keys, ...marks.keys}.length;
}

/// Private reading: no history, stats or reading time, nothing on Read, and
/// nothing sent to the server. All that is kept is the page, here, and not
/// with the normal progress, because that is what Read, the Library's marks
/// and the server show.
///
/// A comic left part way privately opens privately again, at that page.
class PrivateReadingNotifier extends Notifier<PrivateReading> {
  late SharedPreferences _prefs;
  late String _key, _marksKey;

  late PrivateComics _comics;

  @override
  PrivateReading build() {
    _comics = ref.watch(privateComicsProvider);
    _prefs = ref.watch(sharedPrefsProvider);
    final source = ref.watch(activeSourceProvider.select((s) => s.id));
    _key = privatePlacesKey(source);
    _marksKey = privateMarksKey(source);
    if (!canReadPrivately) return const PrivateReading();
    return _now(_prefs.getBool(_alwaysKey) ?? false);
  }

  /// From the prefs, not [state]: the last page is saved as the reader closes,
  /// when a provider that is going away can't be asked for its state.
  Map<String, int> get _saved => switch (_prefs.getString(_key)) {
        final raw? =>
          (jsonDecode(raw) as Map<String, dynamic>).cast<String, int>(),
        null => const {},
      };

  Map<String, List<int>> get _savedMarks => switch (_prefs.getString(_marksKey)) {
        final raw? => {
            for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries)
              e.key: (e.value as List).cast<int>(),
          },
        null => const {},
      };

  PrivateReading _now(bool always) =>
      PrivateReading(always: always, places: _saved, marks: _savedMarks);

  void setAlways(bool on) {
    _prefs.setBool(_alwaysKey, on);
    state = _now(on);
  }

  /// Whether opening [comicId] reads it privately.
  bool opensPrivately(String comicId) =>
      canReadPrivately && (state.always || _saved.containsKey(comicId));

  /// Whether what is read of [comicId] now is private. Every write about a
  /// comic being read asks this first.
  bool covers(String comicId) => _comics.open.contains(comicId);

  void set(String comicId, bool private) =>
      private ? _comics.open.add(comicId) : _comics.open.remove(comicId);

  int? placeOf(String comicId) => _saved[comicId];

  /// Keeps [page], or nothing for the first page and past the last.
  void savePlace(String comicId, int page, int totalPages) {
    final keep = page > 0 && page < totalPages;
    final saved = _saved;
    if (keep ? saved[comicId] == page : !saved.containsKey(comicId)) return;
    _places({
      for (final e in saved.entries)
        if (e.key != comicId) e.key: e.value,
      if (keep) comicId: page,
    });
  }

  void forgetPlace(String comicId) => savePlace(comicId, 0, 0);

  List<int> marksOf(String comicId) => _savedMarks[comicId] ?? const [];

  void saveMarks(String comicId, List<int> pages) {
    final saved = _savedMarks;
    if (listEquals(saved[comicId] ?? const [], pages)) return;
    _marks({
      for (final e in saved.entries)
        if (e.key != comicId) e.key: e.value,
      if (pages.isNotEmpty) comicId: pages,
    });
  }

  void forgetAll() {
    _places(const {});
    _marks(const {});
  }

  void _marks(Map<String, List<int>> marks) {
    marks.isEmpty
        ? _prefs.remove(_marksKey)
        : _prefs.setString(_marksKey, jsonEncode(marks));
    _tell();
  }

  void _places(Map<String, int> places) {
    places.isEmpty
        ? _prefs.remove(_key)
        : _prefs.setString(_key, jsonEncode(places));
    _tell();
  }

  void _tell() {
    // After this turn: a closing reader saves while its provider goes away,
    // when no other provider may change. What is asked is read from the prefs.
    scheduleMicrotask(() {
      if (ref.mounted) {
        state = _now(state.always);
      }
    });
  }
}

/// The comics open, or last open, privately. Not the notifier's state: the
/// reader changes it while it builds, and reads it while it closes.
class PrivateComics {
  final open = <String>{};

  /// How many private readers are on screen, for the app switcher's picture.
  final onScreen = ValueNotifier(0);
}

final privateComicsProvider = Provider<PrivateComics>((_) => PrivateComics());

final privateReadingProvider =
    NotifierProvider<PrivateReadingNotifier, PrivateReading>(
        PrivateReadingNotifier.new);
