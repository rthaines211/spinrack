import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/config/platform.dart';
import 'package:comic_reader_app/providers/mac_server_provider.dart';
import 'package:comic_reader_app/providers/providers.dart';
import 'package:comic_reader_app/services/mac_server.dart';
import 'package:comic_reader_app/models/review_item.dart';
import 'package:comic_reader_app/models/scan_status.dart';
import 'package:comic_reader_app/providers/navigation_provider.dart';
import 'package:comic_reader_app/providers/review_provider.dart';
import 'package:comic_reader_app/providers/scan_status_provider.dart';
import 'package:comic_reader_app/widgets/scan_banner.dart';

class _FakeScan extends ScanStatusNotifier {
  @override
  ScanStatusState build() => const ScanStatusState();
  void fail() => state = const ScanStatusState(
      phase: ScanPhase.error,
      errorMessage: "Scan failed. LCS can't read /Volumes/Comics.",
      status: ScanStatus(lastScanError: "LCS can't read /Volumes/Comics."));
  void finish() => state = const ScanStatusState(phase: ScanPhase.done);
  @override
  void dismiss() => state = const ScanStatusState();
}

class _NoMatching extends MacServerNotifier {
  @override
  MacServerStatus? build() => MacServerStatus.fromMap({'state': 'running'});
}

int _queueSize = 0;

class _FakeQueue extends ReviewQueueNotifier {
  @override
  Future<ReviewQueueState> build() async => ReviewQueueState(
        items: [
          for (var i = 0; i < _queueSize; i++)
            ReviewItem(
              seriesId: '$i', name: 'n$i', state: '', localCoverUrl: '',
              guessVolumeId: '', guessSource: '', guessName: '',
              guessPublisher: '', guessYear: '', guessIssueCount: 0,
              guessCoverUrl: '',
            ),
        ],
      );
}

Future<ProviderContainer> _pump(WidgetTester t, int n,
    {bool inbox = false}) async {
  _queueSize = n;
  await t.pumpWidget(ProviderScope(
    overrides: [
        gutterFeaturesProvider.overrideWithValue(true),
      scanStatusProvider.overrideWith(_FakeScan.new),
      reviewQueueProvider.overrideWith(_FakeQueue.new),
      macServerProvider.overrideWith(_NoMatching.new),
      if (inbox) hiddenDestinationsProvider.overrideWithValue(const {}),
    ],
    child: const MaterialApp(home: Scaffold(body: ScanBanner())),
  ));
  final c = ProviderScope.containerOf(t.element(find.byType(ScanBanner)));
  (c.read(scanStatusProvider.notifier) as _FakeScan).finish();
  await t.pump();
  await t.pump();
  await t.pump();
  return c;
}

void main() {
  testWidgets('done with reviews shows link and does not auto-dismiss',
      (t) async {
    final c = await _pump(t, 2);
    expect(find.text('2 need review'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('2 need review'), findsOneWidget);
    await t.tap(find.text('Review'));
    expect(c.read(navigationProvider), NavDestination.review);
  });

  testWidgets('done with zero reviews auto-dismisses', (t) async {
    await _pump(t, 0);
    expect(find.textContaining('Scan complete'), findsOneWidget);
    expect(find.textContaining('need review'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Scan complete'), findsNothing);
  });

  testWidgets('on the Mac without matching data, no review link', (t) async {
    isMac = true;
    addTearDown(() => isMac = false);
    await _pump(t, 2);
    expect(find.text('Scan done. No series came or went.'), findsOneWidget);
    expect(find.text('Open Inbox'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    await t.pump(const Duration(milliseconds: 300));
  });

  testWidgets('on the Mac it says Inbox, and has a way to close it', (t) async {
    isMac = true;
    addTearDown(() => isMac = false);
    final c = await _pump(t, 2, inbox: true);
    expect(find.text('2 need a match'), findsOneWidget);
    expect(find.textContaining('eview'), findsNothing);
    await t.pump(const Duration(seconds: 5));
    expect(find.text('2 need a match'), findsOneWidget); // stays
    await t.tap(find.byTooltip('Close this message'));
    await t.pumpAndSettle();
    expect(find.text('2 need a match'), findsNothing);
    (c.read(scanStatusProvider.notifier) as _FakeScan).finish();
    for (var i = 0; i < 4; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await t.tap(find.text('Open Inbox'));
    await t.pumpAndSettle();
    expect(c.read(navigationProvider), NavDestination.review);
    expect(c.read(scanStatusProvider).phase, ScanPhase.idle);
    (c.read(scanStatusProvider.notifier) as _FakeScan).fail();
    await t.pumpAndSettle();
    expect(find.textContaining("LCS can't read /Volumes/Comics."), findsOneWidget);
    await t.tap(find.byTooltip('Close this message'));
    await t.pumpAndSettle();
    expect(find.textContaining('/Volumes/Comics'), findsNothing);
  });

  testWidgets('a failed scan says why and stays until it is tapped', (t) async {
    final c = await _pump(t, 0);
    await t.pump(const Duration(seconds: 4));
    (c.read(scanStatusProvider.notifier) as _FakeScan).fail();
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    expect(find.textContaining('Scan complete'), findsNothing);
    await t.tap(find.textContaining("LCS can't read /Volumes/Comics."));
    await t.pumpAndSettle();
    expect(find.textContaining('Scan failed'), findsNothing);
  });

  testWidgets('second scan with zero reviews does not show stale count',
      (t) async {
    final c = await _pump(t, 2);
    expect(find.text('2 need review'), findsOneWidget);
    await t.tap(find.text('Review')); // navigates + dismisses
    await t.pump();
    _queueSize = 0;
    (c.read(scanStatusProvider.notifier) as _FakeScan).finish();
    await t.pump();
    await t.pump();
    await t.pump();
    expect(find.textContaining('Scan complete'), findsOneWidget);
    expect(find.textContaining('need review'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('Scan complete'), findsNothing);
  });
}
