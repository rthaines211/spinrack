// SpinRack's smart filter editor with a list made in LCS: rules it has no
// choices for stay as they are.
import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/smart_filter.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/smart_filter_provider.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/widgets/smart_filter_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Lists extends SmartFilterNotifier {
  bool refuse = true;
  SmartFilter? saved;
  @override
  Future<void> update(int id, SmartFilter filter) async {
    if (refuse) throw ApiException(400, '{"error":"Not a year."}');
    saved = filter;
  }
}

void main() {
  for (final look in [false, true]) {
    testWidgets('keeps the rules it cannot show (new look: $look)', (t) async {
      newLook = look;
      addTearDown(() => newLook = false);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      t.view.physicalSize = const Size(1000, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final lists = _Lists();
      final made = SmartFilter.fromJson(const {
        'id': 3, 'name': 'Mine', 'match': 'any',
        'conditions': [
          {'field': 'folder', 'op': 'any_of', 'value': 'Marvel | DC'},
          {'field': 'last_read', 'op': 'not_within_days', 'value': '90'},
          {'field': 'publisher', 'op': 'eq', 'value': 'Image'},
          {'field': 'file_type', 'op': 'eq', 'value': 'pdf'},
        ],
      });
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          smartFilterNotifierProvider.overrideWith(() => lists),
        ],
        child: MaterialApp(
            home: Scaffold(body: SmartFilterEditor(existing: made))),
      ));
      await t.pumpAndSettle();
      expect(find.text('Folder is any of Marvel, DC'), findsOneWidget);
      expect(find.text('Last read not in the last 90 days'), findsOneWidget);
      expect(find.textContaining('any'), findsNWidgets(2));
      await t.tap(find.byIcon(
              look ? Icons.close_rounded : Icons.remove_circle_outline)
          .last);
      await t.pumpAndSettle();
      final save = find.text(look ? 'Save' : 'Update');
      await t.tap(save);
      await t.pumpAndSettle();
      expect(find.text('Not a year.'), findsOneWidget);
      lists.refuse = false;
      await t.tap(save);
      await t.pumpAndSettle();
      expect(lists.saved!.any, isTrue);
      expect([for (final c in lists.saved!.conditions) '${c.op} ${c.value}'],
          ['any_of Marvel | DC', 'not_within_days 90', 'eq Image']);
    });
  }
}
