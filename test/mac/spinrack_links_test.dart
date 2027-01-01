import 'dart:typed_data';

import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/config/spinrack_links.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/widgets/series_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'settings_clarity_test.dart' show kPng;

class _Mac extends MacServer {
  final codes = <String>[];
  @override
  Future<Uint8List> qrCode(String text) async {
    codes.add(text);
    return Uint8List.fromList(kPng);
  }
}

void main() {
  test('links that open SpinRack are off until it can open them', () {
    expect(spinRackLinks, isFalse);
  });

  test("a series' code says which series, and all of it behind the #", () {
    final u = Uri.parse(
        seriesCodeText(server: 'ab12', id: 'U2FnYQ==', name: 'Saga & Co #1'));
    expect('${u.scheme}://${u.host}${u.path}', openInSpinRackUrl);
    expect(u.hasQuery, isFalse, reason: 'a browser would send it');
    expect(Uri.splitQueryString(u.fragment),
        {'server': 'ab12', 'series': 'U2FnYQ==', 'name': 'Saga & Co #1'});
  });

  testWidgets('the panel asks the server who it is, and can try again',
      (t) async {
    isMac = true;
    addTearDown(() => isMac = false);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final mac = _Mac();
    String? id;
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        macServerClientProvider.overrideWithValue(mac),
        lcsIdLookupProvider
            .overrideWithValue((url, {headers = const {}}) async => id),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
              onPressed: () =>
                  showSeriesCode(context, id: 's1', name: 'Saga'),
              child: const Text('open')),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Check that the server is running.'), findsOneWidget);
    expect(mac.codes, isEmpty);
    id = 'ab12';
    await t.tap(find.text('Try Again'));
    await t.pumpAndSettle();
    expect(mac.codes, [seriesCodeText(server: 'ab12', id: 's1', name: 'Saga')]);
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('lets nobody in'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
