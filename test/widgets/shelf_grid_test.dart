import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/widgets/shelf_grid.dart';
import 'package:comic_reader_app/widgets/shop_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/providers/providers.dart';

void main() {
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  late ScrollController scroll;
  late List<int> built;

  Future<void> pump(WidgetTester t,
      {double width = 960, int count = 200, bool still = false}) async {
    scroll = ScrollController();
    addTearDown(scroll.dispose);
    built = [];
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 700);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // One list for good, as the pages hand it over while the window resizes.
    final list = CustomScrollView(controller: scroll, slivers: [
      ShelfGrid(
        itemCount: count,
        itemBuilder: (_, i) {
          built.add(i);
          return ShelfItem(
            key: ValueKey(i),
            title: 'Comic $i',
            line: '3 issues',
            semanticLabel: 'Comic $i',
            cover: const ColoredBox(color: Color(0xFF123456)),
            onOpen: () {},
          );
        },
      ),
    ]);
    await t.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        builder: still
            ? (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: child!)
            : null,
        home: Material(child: list),
      ),
    ));
    await t.pump();
  }

  Future<void> drag(WidgetTester t, double width) async {
    t.view.physicalSize = Size(width, 700);
    await t.pump();
  }

  Rect seen(WidgetTester t, int i) => t.getRect(find.byKey(ValueKey(i)));

  /// How many stand on the first shelf in view.
  int across(WidgetTester t) {
    final tops = [
      for (final e in find.byType(ShelfItem).evaluate())
        t.getTopLeft(find.byWidget(e.widget)).dy,
    ];
    return tops.where((y) => y == tops.first).length;
  }

  testWidgets('a wider window lays the shelves out without building them again',
      (t) async {
    await pump(t);
    built.clear();
    final width = seen(t, 0).width;
    for (var w = 961.0; w <= 980; w++) {
      await drag(t, w);
    }
    expect(across(t), 6);
    expect(seen(t, 0).width, greaterThan(width)); // it did grow
    expect(built, isEmpty);
  });

  testWidgets('one more across: every comic starts where it was, then glides',
      (t) async {
    await pump(t, width: 990);
    expect(across(t), 6);
    final before = [for (var i = 0; i < 12; i++) seen(t, i)];
    await drag(t, 1030);
    // A new shelf's worth across, drawn exactly where the old ones stood.
    for (final i in [0, 1, 5, 7, 11]) {
      expect(seen(t, i).left, moreOrLessEquals(before[i].left, epsilon: 0.01),
          reason: '$i');
      expect(seen(t, i).top, moreOrLessEquals(before[i].top, epsilon: 0.01),
          reason: '$i');
      expect(seen(t, i).width, moreOrLessEquals(before[i].width, epsilon: 0.01),
          reason: '$i');
    }
    // One going from a shelf's start to the other end of the shelf above
    // doesn't cross the window: it fades in there.
    expect(seen(t, 6).left, greaterThan(800));
    expect(find.byType(ShelfItem).evaluate(), isNotEmpty);

    var last = seen(t, 5).left;
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 40));
      expect(seen(t, 5).left, lessThanOrEqualTo(last));
      last = seen(t, 5).left;
    }
    await t.pump(const Duration(milliseconds: 40));
    expect(across(t), 7);
    expect(seen(t, 7).left, seen(t, 0).left);
  });

  testWidgets('turning round mid-glide carries on from where things are',
      (t) async {
    await pump(t, width: 990);
    await drag(t, 1030);
    await t.pump(const Duration(milliseconds: 80));
    final mid = [for (final i in [1, 5, 8]) seen(t, i)];
    await drag(t, 990);
    for (final (n, i) in [1, 5, 8].indexed) {
      expect(seen(t, i).left, moreOrLessEquals(mid[n].left, epsilon: 0.01));
      expect(seen(t, i).top, moreOrLessEquals(mid[n].top, epsilon: 0.01));
    }
    await t.pump(ShelfGrid.glide);
    await t.pump(ShelfGrid.glide);
    expect(across(t), 6);
  });

  testWidgets('scrolled down, the same comics stay at the top', (t) async {
    await pump(t, width: 960);
    scroll.jumpTo(3000);
    await t.pump();
    int first() => [
          for (final e in find.byType(ShelfItem).evaluate())
            if (t.getRect(find.byWidget(e.widget)).bottom > 0)
              (e.widget.key! as ValueKey<int>).value
        ].reduce((a, b) => a < b ? a : b);
    final top = first();
    final y = seen(t, top).top;
    for (final w in [970.0, 980.0, 990.0]) {
      await drag(t, w);
      expect(first(), top);
      expect(seen(t, top).top, moreOrLessEquals(y, epsilon: 12));
    }
    // Back and forth over the edge, over and over.
    for (var i = 0; i < 10; i++) {
      await drag(t, i.isEven ? 1030 : 990);
      await t.pump(ShelfGrid.glide);
      await t.pump(ShelfGrid.glide);
      final shown = [
        for (var c = 0; c < across(t); c++) first() + c,
      ];
      expect(shown, contains(top));
    }
    expect(first(), top);
    await drag(t, 960);
    expect(seen(t, top).top, moreOrLessEquals(y, epsilon: 1));
  });

  testWidgets('with less motion they are just there', (t) async {
    await pump(t, width: 990, still: true);
    await drag(t, 1030);
    expect(across(t), 7);
    final there = seen(t, 8);
    await t.pump(const Duration(milliseconds: 60));
    expect(seen(t, 8), there);
  });

  testWidgets('a scroll while they glide moves everything along', (t) async {
    await pump(t, width: 990);
    scroll.jumpTo(1000);
    await t.pump();
    await drag(t, 1030);
    await t.pump(const Duration(milliseconds: 60));
    scroll.jumpTo(scroll.offset + 100);
    await t.pump(ShelfGrid.glide);
    await t.pump(ShelfGrid.glide);
    expect(t.takeException(), isNull);
    expect(across(t), 7);
  });
}
