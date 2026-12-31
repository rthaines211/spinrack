// The app writes what the widgets read, in two languages: nothing but this test
// says when one of them moves on without the other.

import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/services/widgets/widget_snapshot.dart';
import 'package:flutter_test/flutter_test.dart';

import 'example_snapshot.dart';

const _folder = 'ios/SpinRackWidgets';

void main() {
  final swift = File('$_folder/WidgetData.swift').readAsStringSync();
  final structs = {
    for (final m in RegExp(r'struct (\w+): Decodable \{(.*?)\n\}', dotAll: true)
        .allMatches(swift))
      m[1]!: {
        for (final f
            in RegExp(r'^  let (\w+): (\S+)$', multiLine: true).allMatches(m[2]!))
          f[1]!: f[2]!,
      },
  };

  /// Reads [json] as Swift would, and fails where that would.
  void decode(Object? json, String type, String at) {
    if (type.endsWith('?')) {
      if (json == null) return;
      return decode(json, type.substring(0, type.length - 1), at);
    }
    expect(json, isNotNull, reason: '$at is never null in Swift');
    if (type.startsWith('[')) {
      for (final (i, item) in (json as List).indexed) {
        decode(item, type.substring(1, type.length - 1), '$at[$i]');
      }
      return;
    }
    switch (type) {
      case 'Int':
        expect(json, isA<int>(), reason: at);
      case 'Double':
        expect(json, isA<num>(), reason: at);
      case 'Bool':
        expect(json, isA<bool>(), reason: at);
      case 'String':
        expect(json, isA<String>(), reason: at);
      default:
        final fields = structs[type];
        expect(fields, isNotEmpty, reason: '$type is in WidgetData.swift');
        for (final f in fields!.entries) {
          decode((json as Map)[f.key], f.value, '$at.${f.key}');
        }
    }
  }

  Object? throughJson(Map<String, Object?> s) => jsonDecode(jsonEncode(s));

  test('the widgets can read what the app writes', () {
    expect(structs.keys, containsAll(['Snapshot', 'Reading', 'Day', 'Panel']));
    decode(throughJson(exampleSnapshot()), 'Snapshot', 'snapshot');
    decode(throughJson(widgetSnapshotWithoutPro()), 'Snapshot', 'without Pro');
    decode(
        throughJson(widgetSnapshot(
            source: 's',
            accent: (fill: 'E9B44C', on: '111111'),
            hasComics: false,
            reading: null,
            added: [(id: 'a', name: 'A', cover: null, url: widgetLink('series'))],
            days: withoutHiddenDays(
                (exampleSnapshot()['days'] as List), (_, _) => true))),
        'Snapshot',
        'nothing to show');
    expect(swift, contains('snapshot.v == $widgetSnapshotVersion'));
  });

  // To make it again: UPDATE_EXAMPLE=1 flutter test test/home_widgets
  test('the example in the build is up to date, with its pictures', () {
    const pretty = JsonEncoder.withIndent('  ');
    // Only the first day is ever drawn, and its moment depends on where this
    // runs.
    final example = exampleSnapshot();
    example['days'] = [
      {...(example['days'] as List).first as Map<String, Object?>, 'from': 0},
    ];
    final json = '${pretty.convert(example)}\n';
    final file = File('$_folder/Example/Example.json');
    if (Platform.environment['UPDATE_EXAMPLE'] == '1') {
      file.writeAsStringSync(json);
    }
    expect(file.readAsStringSync(), json);
    final pictures = {
      for (final f in Directory('$_folder/Example').listSync())
        if (f.path.endsWith('.png')) f.uri.pathSegments.last,
    };
    expect(pictures, widgetCovers(example));
  });

  test('every address the widgets make themselves has a place in the app', () {
    final links = File('lib/services/widgets/widget_links.dart').readAsStringSync();
    final used = {
      for (final f in Directory(_folder).listSync())
        if (f.path.endsWith('.swift'))
          for (final m in RegExp(r'spinrack://(\w+)')
              .allMatches(File(f.path).readAsStringSync()))
            m[1]!,
    };
    expect(used, {'pro', 'read', 'library', 'stats'});
    for (final place in used) {
      expect(links, contains("'$place'"));
    }
    // Siri and the Shortcuts app.
    expect(File('ios/Runner/ContinueReading.swift').readAsStringSync(),
        contains('"spinrack://continue"'));
    expect(links, contains("'continue'"));
  });

  group('the build', () {
    String text(String path) => File(path).readAsStringSync();
    const group = r'group.$(GUTTER_BUNDLE_ID)';

    test('the app and its widgets share one folder, in both builds', () {
      for (final f in [
        'ios/Runner/Info.plist',
        'ios/Runner/Runner.entitlements',
        'ios/Runner/Store.entitlements',
        '$_folder/Info.plist',
        '$_folder/SpinRackWidgets.entitlements',
      ]) {
        expect(text(f), contains('<string>$group</string>'), reason: f);
      }
    });

    test('they carry the version of the app, or it is refused', () {
      final plist = text('$_folder/Info.plist');
      expect(plist, contains(r'<string>$(FLUTTER_BUILD_NAME)</string>'));
      expect(plist, contains(r'<string>$(FLUTTER_BUILD_NUMBER)</string>'));
      expect(text('ios/Flutter/Widgets.xcconfig'), contains('Flavor.xcconfig'));
    });

    test('every file is in the project', () {
      final project = text('ios/Runner.xcodeproj/project.pbxproj');
      for (final f in Directory(_folder).listSync()) {
        final name = f.uri.pathSegments.where((s) => s.isNotEmpty).last;
        if (name.endsWith('.swift')) {
          expect(project, contains('$name in Sources'));
        }
      }
      for (final f in ['WidgetBridge.swift in Sources',
          'ContinueReading.swift in Sources', 'Example in Resources',
          'Bangers-Regular.ttf in Resources',
          r'"$(GUTTER_BUNDLE_ID).widgets"']) {
        expect(project, contains(f));
      }
    });
  });
}
