import 'dart:io';

import 'package:comic_reader_app/services/pro_offers.dart';
import 'package:flutter_test/flutter_test.dart';

/// One way into a Pro feature: a call that, where it stands in lib/, must have
/// one of [gates] in the lines above it.
class _Door {
  final Pattern call;
  final List<String> gates;

  /// Files where the call is the feature itself, or takes over a choice that
  /// was already let through, with why.
  final Map<String, String> free;

  /// How far above the call its gate may stand, in lines.
  final int reach;
  const _Door(this.call, this.gates, [this.free = const {}, this.reach = 60]);
}

/// What each feature is opened with, and the tests that try it without Pro.
/// A new [ProFeature] doesn't compile until it has a line here.
({List<_Door> doors, List<String> tests}) _of(ProFeature feature) =>
    switch (feature) {
      ProFeature.zoom => (
          doors: [
            _Door(
                RegExp(r"zoomMode: (v\b|'panels'|.*'panels' :)"),
                ['_zoomAllowed()', 'zoomTrialCovers(', 'claimZoomTrial('],
                {
                  'lib/providers/settings_provider.dart':
                      'reads a saved balloon zoom as panels; the reader checks',
                  'lib/screens/mac_settings_screen.dart':
                      'the Mac app has no Pro to buy',
                }),
            _Door('isSpread: (', ['calculateDisplayRect(']),
          ],
          tests: [
            'test/reader/zoom_trial_test.dart',
            'test/reader/spread_zoom_test.dart',
            'test/widgets/reader_aa_panel_test.dart',
          ],
        ),
      ProFeature.curl => (
          doors: [
            _Door(RegExp(r"pageAnimation: (v\b|'curl')"), ['_curlAllowed()']),
          ],
          tests: ['test/reader/curl_trial_test.dart'],
        ),
      ProFeature.downloads => (
          doors: [
            _Door(RegExp(r'(manager|downloadManagerProvider\))\??\s*\.?enqueue\('),
                ['requireProDownloads(']),
          ],
          tests: ['test/widgets/pro_sheet_test.dart'],
        ),
      ProFeature.servers => (
          doors: [
            _Door('.save(found: found)', ['mayAddServer(']),
            _Door('addCloud(context', ['mayAddServer(']),
          ],
          tests: ['test/screens/servers_screen_test.dart'],
        ),
      ProFeature.stats => (
          doors: [
            _Door('LookStatsPage()', ['class StatsScreen']),
            _Door('LookHistoryScreen(),', [], {
              'lib/widgets/look_stats.dart': 'on the Stats page, which is locked',
            }),
          ],
          tests: [
            'test/screens/stats_pro_gate_test.dart',
            'test/widgets/look_stats_test.dart',
          ],
        ),
      ProFeature.locks => (
          doors: [
            _Door('.addRule(', ['readyToLock(']),
            _Door(RegExp(r'\.setLocked\([^)]*(locked|true)\)'), ['readyToLock(']),
          ],
          tests: ['test/privacy/lock_screens_test.dart'],
        ),
      ProFeature.private => (
          doors: [
            _Door('.setAlways(', ['requirePro(']),
            _Door(RegExp(r'(open|_openIssue)\([^)]*private: true'), ['requirePro(']),
            _Door('.setPrivate(', ['requirePro(']),
          ],
          tests: ['test/reader/private_reading_test.dart'],
        ),
      ProFeature.widgets => (
          doors: [
            _Door('widgetSnapshot(', ['read(proProvider)'],
                {'lib/services/widgets/widget_snapshot.dart': 'makes it'}, 100),
          ],
          tests: [
            'test/home_widgets/widget_sync_test.dart',
            'test/home_widgets/widget_links_test.dart',
          ],
        ),
    };

void main() {
  final files = {
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File && f.path.endsWith('.dart'))
        f.path.replaceAll(r'\', '/'): f.readAsLinesSync(),
  };

  for (final feature in ProFeature.values) {
    group('${feature.name}:', () {
      for (final door in _of(feature).doors) {
        test('every ${door.call} has its gate', () {
          var found = 0;
          final open = <String>[];
          files.forEach((path, lines) {
            for (final (i, line) in lines.indexed) {
              if (line.trimLeft().startsWith('//') ||
                  !line.contains(door.call)) {
                continue;
              }
              found++;
              if (door.free.containsKey(path)) continue;
              final above =
                  lines
                  .sublist(i < door.reach ? 0 : i - door.reach, i + 1)
                  .join('\n');
              if (!door.gates.any(above.contains)) open.add('$path:${i + 1}');
            }
          });
          expect(found, isPositive, reason: 'renamed? Then name it here too.');
          expect(open, isEmpty,
              reason: '${feature.name} opens here without Pro. '
                  'Ask ${door.gates.join(' or ')} first.');
        });
      }

      test('is tried without Pro', () {
        for (final path in _of(feature).tests) {
          expect(File(path).readAsStringSync(), contains(RegExp(r'isStore = true|proProvider|FakeProStore')),
              reason: path);
        }
      });
    });
  }

  test('the Stats page of either look is locked without Pro', () {
    for (final path in [
      'lib/screens/stats_screen.dart',
      'lib/widgets/look_stats.dart',
    ]) {
      expect(files[path]!.join('\n'), contains('!ref.watch(proProvider)'));
    }
  });
}
