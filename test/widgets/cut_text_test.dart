import 'dart:ui' show PointerDeviceKind;

import 'package:comic_reader_app/widgets/cut_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('only a name that is cut off shows whole under the pointer',
      (t) async {
    Future<void> pump(double width) => t.pumpWidget(MaterialApp(
        home: Center(
            child: SizedBox(
                width: width, child: const CutText('Favorites',
                    style: TextStyle(fontSize: 14))))));
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    // How many times the name shows: 2 with the tooltip. An empty tooltip is a
    // gray box, so none may be there at all.
    Future<int> hover() async {
      await mouse.moveTo(t.getCenter(find.byType(CutText)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.pump(const Duration(milliseconds: 300));
      final shown = find.text('Favorites').evaluate().length;
      expect(find.byType(Tooltip), shown == 2 ? findsOneWidget : findsNothing);
      await mouse.moveTo(Offset.zero);
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 1));
      return shown;
    }

    await pump(400);
    expect(await hover(), 1);
    await pump(60);
    expect(await hover(), 2);
    await pump(400);
    expect(await hover(), 1);
  });
}
