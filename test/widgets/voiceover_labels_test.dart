import 'package:comic_reader_app/config/flavor.dart';
import 'package:comic_reader_app/models/download_item.dart';
import 'package:comic_reader_app/providers/connectivity_provider.dart';
import 'package:comic_reader_app/providers/download_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/screens/settings_screen.dart';
import 'package:comic_reader_app/services/api_client.dart';
import 'package:comic_reader_app/services/download_manager.dart';
import 'package:comic_reader_app/widgets/download_button.dart';
import 'package:comic_reader_app/widgets/look_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Online extends ConnectivityNotifier {
  @override
  bool build() => true;
}

/// Everything VoiceOver can press on screen that it would read no words for.
List<String> unnamed(WidgetTester t) {
  final found = <String>[];
  void walk(SemanticsNode node) {
    final d = node.getSemanticsData();
    final words = '${d.label}${d.tooltip}${d.value}${d.hint}'.trim();
    if (!node.isMergedIntoParent &&
        d.hasAction(SemanticsAction.tap) &&
        words.isEmpty) {
      found.add('${node.rect.size} around ${[
        for (final c in node
            .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder))
          c.getSemanticsData().label
      ]}');
    }
    node.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(t.getSemantics(find.byType(MaterialApp)));
  return found;
}

void main() {
  tearDown(() => newLook = false);

  Future<void> show(WidgetTester t, Widget home,
      {DownloadManagerState downloads = const DownloadManagerState()}) async {
    t.view.physicalSize = const Size(390, 3000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        connectivityProvider.overrideWith(_Online.new),
        downloadStateProvider.overrideWith((ref) => Stream.value(downloads)),
        apiClientProvider
            .overrideWithValue(ApiClient(baseUrl: 'http://t', deviceId: 'd')),
      ],
      child: MaterialApp(home: home),
    ));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
  }

  testWidgets('Settings: Theme reads its name and what it is set to',
      (t) async {
    await show(t, const SettingsScreen());
    expect(
        t.getSemantics(find.bySemanticsLabel(RegExp('^Theme, '))),
        isSemantics(isButton: true, hasTapAction: true));
    expect(find.bySemanticsLabel('Clear Image Cache'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp("^Pretend I'm Offline")),
        findsOneWidget);
    expect(unnamed(t), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('look D Settings: every control has a name', (t) async {
    newLook = true;
    await show(t, const SettingsScreen());
    expect(find.text('Theme'), findsOneWidget);
    expect(unnamed(t), isEmpty);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a look D row is one button; what stands at its end is another',
      (t) async {
    var row = 0, end = 0;
    await show(
        t,
        Scaffold(
          body: Column(children: [
            LookRow('Queues',
                subtitle: '3 waiting',
                trailing: LookIconButton(Icons.edit,
                    label: 'Edit', onTap: () => end++),
                onTap: () => row++),
          ]),
        ));
    expect(unnamed(t), isEmpty);
    t.semantics.tap(find.semantics.byLabel(RegExp('^Queues')));
    t.semantics.tap(find.semantics.byLabel('Edit'));
    expect((row, end), (1, 1));
  });

  testWidgets('a download button says what it does, then how it went',
      (t) async {
    Widget button() => Scaffold(
        body: DownloadButton(comicId: 'c', sourceId: 's', onTap: () {}));
    await show(t, button());
    expect(find.bySemanticsLabel('Download'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await show(t, button(),
        downloads: DownloadManagerState(completed: [
          DownloadItem(
              comicId: 'c',
              sourceId: 's',
              seriesId: 'x',
              seriesName: 'X',
              comicName: 'X 001.cbz',
              totalBytes: 1,
              downloadedBytes: 1,
              status: DownloadStatus.completed,
              addedAt: DateTime(2026)),
        ]));
    expect(find.bySemanticsLabel('Downloaded'), findsOneWidget);
    expect(unnamed(t), isEmpty);
  });
}
