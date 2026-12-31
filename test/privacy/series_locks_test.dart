import 'package:comic_reader_app/models/series.dart';
import 'package:comic_reader_app/services/series_locks.dart';
import 'package:flutter_test/flutter_test.dart';

Series _s(String id, {String? publisher, List<String> genres = const []}) =>
    Series(
      id: id,
      name: id,
      folderPath: '',
      issueCount: 1,
      readCount: 0,
      coverUrl: '',
      publisher: publisher,
      genres: genres,
      createdAt: DateTime(2024),
      updatedAt: DateTime(2024),
    );

void main() {
  final saga = _s('saga', publisher: 'Image', genres: ['Fantasy', 'Mature']);
  final bone = _s('bone', publisher: 'Cartoon Books', genres: ['Fantasy']);
  const image = LockRule(LockBy.publisher, 'Image');
  const mature = LockRule(LockBy.genre, 'Mature');

  test('locked by hand, and let out again', () {
    final locks = const SeriesLocks().withSeries(saga, locked: true);
    expect(locks.covers(saga), isTrue);
    expect(locks.covers(bone), isFalse);
    expect(locks.withSeries(saga, locked: false).isEmpty, isTrue);
  });

  test('a rule goes by the name, whatever its case and spaces', () {
    expect(const LockRule(LockBy.publisher, ' image ').covers(saga), isTrue);
    expect(const LockRule(LockBy.genre, 'MATURE').covers(saga), isTrue);
    expect(mature.covers(bone), isFalse);
    // A series with no publisher matches no publisher.
    expect(image.covers(_s('x')), isFalse);
  });

  test("a publisher stays locked when LCS changes its name's spelling", () {
    for (final (locked, now) in [
      ('VIZ Media', 'Viz'),
      ('VIZ Media, LLC', 'Viz'),
      ('Titan', 'Titan Comics'),
      ('Oni Press, Inc.', 'Oni Press'),
      ('Boom! Comics', 'BOOM! Studios'),
      ('DarkHorse', 'Dark Horse Comics'),
      ('Kodansha USA', 'Kodansha Comics USA'),
      ('Drawn and Quarterly', 'Drawn & Quarterly'),
      ('Archie Comic Publications', 'Archie Comics'),
      ('Marvel Comics Group', 'Marvel'),
      ('AWA Upshot', 'AWA Studios'),
      ('Humanoids Inc', 'Humanoids'),
    ]) {
      expect(LockRule(LockBy.publisher, locked).covers(_s('x', publisher: now)),
          isTrue,
          reason: '$locked, $now');
    }
    for (final (locked, other) in [
      ('First Comics', 'First Second Books'),
      ('Black Mask Studios', 'Dark Horse Comics'),
      ('Marvel', 'DC Comics'),
      ('Comics', 'DC Comics'),
    ]) {
      expect(LockRule(LockBy.publisher, locked).covers(_s('x', publisher: other)),
          isFalse,
          reason: '$locked, $other');
    }
  });

  test('a collection rule goes by the members it was last given', () {
    const rule = LockRule(LockBy.collection, 'Night',
        collectionId: 4, members: {'bone'});
    expect(rule.covers(bone), isTrue);
    expect(rule.covers(saga), isFalse);
    // Renamed on the server, it is still the same collection.
    expect(
        rule.sameAs(const LockRule(LockBy.collection, 'Late', collectionId: 4)),
        isTrue);
  });

  test('taking the lock off one series a rule covers leaves the rule', () {
    final locks = const SeriesLocks().withRule(image);
    final out = locks.withSeries(saga, locked: false);
    expect(out.covers(saga), isFalse);
    expect(out.covers(_s('monstress', publisher: 'Image')), isTrue);
    // Locking it again only drops the exception: the rule locks it.
    final back = out.withSeries(saga, locked: true);
    expect(back.covers(saga), isTrue);
    expect(back.ids, isEmpty);
    expect(back.except, isEmpty);
  });

  test('a rule taken off keeps what was locked by hand', () {
    final locks = const SeriesLocks()
        .withSeries(bone, locked: true)
        .withRule(image)
        .withoutRule(image);
    expect(locks.covers(bone), isTrue);
    expect(locks.covers(saga), isFalse);
  });

  test('says which rule locks a series, and none for one locked by hand', () {
    final locks = const SeriesLocks()
        .withSeries(bone, locked: true)
        .withRule(const LockRule(LockBy.genre, 'Fantasy'));
    expect(locks.ruleFor(saga)?.name, 'Fantasy');
    expect(locks.ruleFor(bone), isNull);
  });

  test('before the library is read, what the rules matched last time counts',
      () {
    final locks = const SeriesLocks()
        .withSeries(bone, locked: true)
        .withRule(image)
        .copyWith(matched: {'saga', 'gone'}, except: {'gone'});
    expect(locks.lockedIn(null), {'bone', 'saga'});
    expect(locks.lockedIn([bone, saga]), {'bone', 'saga'});
  });

  test('comes back as saved', () {
    final locks = const SeriesLocks()
        .withSeries(bone, locked: true)
        .withRule(image)
        .withRule(const LockRule(LockBy.collection, 'Night',
            collectionId: 4, members: {'a', 'b'}))
        .withSeries(saga, locked: false)
        .copyWith(matched: {'a'});
    final back = SeriesLocks.decode(locks.encode());
    expect(back.ids, locks.ids);
    expect(back.except, {'saga'});
    expect(back.matched, {'a'});
    expect(back.rules.last.collectionId, 4);
    expect(back.rules.last.members, {'a', 'b'});
    expect(SeriesLocks.decode(null).isEmpty, isTrue);
    // A rule from a newer version is skipped, not a crash.
    expect(SeriesLocks.decode('{"rules":[{"by":"mood","name":"x"}]}').rules,
        isEmpty);
  });

  test('a list saved while part of it was hidden keeps the hidden part', () {
    bool hidden(String id) => id.startsWith('h');
    const all = ['h0', 'a', 'h1', 'b', 'c', 'h2'];
    // Not touched, reordered, one dropped, one added.
    expect(withHidden(['a', 'b', 'c'], all, hidden), all);
    expect(withHidden(['c', 'b', 'a'], all, hidden),
        ['h0', 'c', 'h2', 'b', 'a', 'h1']);
    expect(withHidden(['a', 'c'], all, hidden), ['h0', 'a', 'h1', 'c', 'h2']);
    expect(withHidden(['a', 'b', 'c', 'new'], all, hidden),
        ['h0', 'a', 'h1', 'b', 'c', 'h2', 'new']);
    expect(withHidden([], ['h0', 'h1'], hidden), ['h0', 'h1']);
  });
}
