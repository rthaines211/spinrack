import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/reader_settings.dart';
import 'package:comic_reader_app/widgets/reader_settings_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final mac in [true, false]) {
    testWidgets(
        mac
            ? 'Mac: no thumb, holding hand or volume keys'
            : 'iPad: thumb, holding hand and volume keys', (tester) async {
      isMac = mac;
      addTearDown(() => isMac = false);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ControlsGroup(
              settings: const ReaderSettings(tapZoneLayout: 'thumb'),
              onChanged: (_) {},
              accent: Colors.blue,
            ),
          ),
        ),
      ));
      final there = mac ? findsNothing : findsWidgets;
      expect(find.text('Thumb'), there);
      expect(find.text('Holding hand'), there);
      expect(find.textContaining('olume'), there);
    });
  }
}
