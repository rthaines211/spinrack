import 'package:comic_reader_app/services/quick_open.dart';
import 'package:flutter_test/flutter_test.dart';

QuickPlace _s(String name, [int? readDaysAgo]) => QuickPlace(
    QuickKind.series, name, name,
    lastRead: readDaysAgo == null
        ? null
        : DateTime(2026, 12, 30).subtract(Duration(days: readDaysAgo)));

const _pages = [
  QuickPlace(QuickKind.page, 'server', 'Server'),
  QuickPlace(QuickKind.page, 'inbox', 'Inbox'),
];

void main() {
  List<String> found(List<QuickPlace> all, String typed) =>
      [for (final p in quickPlaces(all, typed)) p.name];

  test('three letters find the right series first', () {
    final all = [
      _s('Wombat Weekly', 1),
      _s('The Batman'),
      _s('Batgirl', 9),
      _s('Batman: Year One', 2),
      _s('The Amazing Spider-Man'),
      _s('Étoile'),
      _s('X-Men'),
      _s('Saga of the Swamp Thing', 1),
      _s('Saga'),
      ..._pages,
    ];
    // The one read last, then the other read one, then the rest.
    expect(found(all, 'bat'),
        ['Batman: Year One', 'Batgirl', 'The Batman', 'Wombat Weekly']);
    expect(found(all, 'saga').first, 'Saga'); // the whole name
    expect(found(all, 'asm').first, 'The Amazing Spider-Man');
    expect(found(all, 'tas').first, 'The Amazing Spider-Man');
    expect(found(all, 'spi').first, 'The Amazing Spider-Man');
    expect(found(all, 'ba ye').first, 'Batman: Year One');
    expect(found(all, 'eto').first, 'Étoile');
    expect(found(all, 'xme').first, 'X-Men');
    expect(found(all, 'x-m').first, 'X-Men');
    expect(found(all, 'inb'), ['Inbox']);
    expect(found(all, 'qqq'), isEmpty);
  });

  test('a series before a list and a page of the same name', () {
    const list = QuickPlace(QuickKind.collection, '1', 'Server');
    expect([for (final p in quickPlaces([..._pages, list, _s('Server')], 'ser')) p.kind],
        [QuickKind.series, QuickKind.collection, QuickKind.page]);
  });

  test('nothing typed: read last, then the pages', () {
    expect(found([_s('A'), _s('B', 5), _s('C', 1), ..._pages], ' '),
        ['C', 'B', 'Server', 'Inbox']);
  });
}
