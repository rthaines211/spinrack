import 'package:comic_reader_app/config/sort_title.dart';
import 'package:flutter_test/flutter_test.dart';

/// [names] in the order the library lists them, whatever order they come in.
List<String> _sorted(List<String> names) {
  final a = [...names]..sort(compareTitles);
  final b = [...names.reversed]..sort(compareTitles);
  expect(a, b);
  return a;
}

void main() {
  test('every script has an order of its own', () {
    for (final want in [
      ['Аврора', 'Бэтмен', 'Ёлка', 'Жук', 'Щит', 'Ящик'],
      ['Євген', 'Їжак', 'Київ'],
      ['가나', '나루토', '원피스', '하이큐'],
      ['あずみ', 'アキラ', 'ナルト', 'ひまわり', 'ワンピース'],
      ['一人之下', '七龙珠', '海贼王'],
      ['Άλφα', 'Βήτα', 'Ωμέγα'],
    ]) {
      final got = _sorted(want.reversed.toList());
      if (want.first == 'あずみ') {
        expect(got, ['アキラ', 'あずみ', 'ナルト', 'ひまわり', 'ワンピース']);
      } else {
        expect(got, want);
      }
    }
  });

  test('accents file with their letter', () {
    expect(_sorted(['Fables', 'Étoile', 'Eternals', 'Zorro', 'Ångström', 'Batman', 'Ếch']),
        ['Ångström', 'Batman', 'Ếch', 'Eternals', 'Étoile', 'Fables', 'Zorro']);
    expect(sectionKey('Étoile'), 'E');
    expect(sectionKey('E\u0301toile'), 'E'); // as some disks store it
    expect(sectionKey('ＡＫＩＲＡ'), 'A');
    expect(sortTitle('Pokémon!'), 'pokemon');
  });

  test('two names that file alike keep one order', () {
    expect(_sorted(['Étoile', 'Etoile']), ['Etoile', 'Étoile']);
    expect(_sorted(['!!!', '???']), ['!!!', '???']);
  });

  test('sections stay in one piece', () {
    final names = _sorted([
      '進撃の巨人', 'Zorro', '100 Bullets', 'Étoile', 'Saga', 'Ведьмак', 'Eden', //
      '2000 AD', '🦇', '𠮷野家', 'アキラ', '…', 'Akira', 'ＢＬＥＡＣＨ', '２０世紀少年',
    ]);
    final sections = <String>[];
    for (final n in names) {
      if (sections.isEmpty || sections.last != sectionKey(n)) {
        sections.add(sectionKey(n));
      }
    }
    expect(sections, ['#', 'A', 'B', 'E', 'S', 'Z']);
    expect(sortTitle('「進撃の巨人」'), sortTitle('進撃の巨人'));
    expect(sortTitle('𠮷'), endsWith('𠮷'));
  });
}
