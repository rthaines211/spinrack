import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/models/reader_settings.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/providers/series_direction_provider.dart';

Future<ProviderContainer> make(Map<String, Object> initial) async {
  SharedPreferences.setMockInitialValues(initial);
  final prefs = await SharedPreferences.getInstance();
  return ProviderContainer(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => isMac = true);
  tearDown(() => isMac = false);

  const ltr = ReaderSettings();

  test('override applies only to its series', () async {
    final c = await make({});
    await c.read(seriesDirectionProvider.notifier).set('s1', 'rtl');
    final o = c.read(seriesDirectionProvider);
    expect(effectiveReaderSettings(ltr, 's1', o).readingDirection, 'rtl');
    expect(effectiveReaderSettings(ltr, 's2', o).readingDirection, 'ltr');
    expect(effectiveReaderSettings(ltr, null, o).readingDirection, 'ltr');
  });

  test('a right-to-left book, unless its series was set otherwise', () async {
    final c = await make({});
    await c.read(seriesDirectionProvider.notifier).set('s1', 'ltr');
    final o = c.read(seriesDirectionProvider);
    String dir(String? id) =>
        effectiveReaderSettings(ltr, id, o, bookIsRtl: true).readingDirection;
    expect(dir('s1'), 'ltr');
    expect(dir('s2'), 'rtl');
    expect(dir(null), 'rtl');
  });

  test('the iPad keeps a series\' own direction too', () async {
    isMac = false;
    final c = await make({});
    await c.read(seriesDirectionProvider.notifier).set('s1', 'rtl');
    final o = c.read(seriesDirectionProvider);
    expect(effectiveReaderSettings(ltr, 's1', o).readingDirection, 'rtl');
    expect(effectiveReaderSettings(ltr, 's2', o).readingDirection, 'ltr');
  });

  test('persists across a new container', () async {
    final c = await make({});
    await c.read(seriesDirectionProvider.notifier).set('s1', 'rtl');
    final prefs = await SharedPreferences.getInstance();
    final c2 = ProviderContainer(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    expect(c2.read(seriesDirectionProvider), {'s1': 'rtl'});
  });
}
