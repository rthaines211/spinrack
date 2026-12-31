import 'package:comic_reader_app/widgets/swipe_back.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> went;
  late bool twoFingers;

  Future<void> pump(WidgetTester t) async {
    went = [];
    twoFingers = true;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SwipeBack.channel, (call) async => twoFingers);
    addTearDown(() => t.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SwipeBack.channel, null));
    await t.pumpWidget(MaterialApp(
      home: SwipeBack(
        onBack: () => went.add('back'),
        onForward: () => went.add('forward'),
        child: Column(children: [
          SizedBox(
            height: 100,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (var i = 0; i < 30; i++) const SizedBox(width: 100),
            ]),
          ),
          Expanded(
            child: ListView(children: [
              for (var i = 0; i < 30; i++)
                SizedBox(height: 100, child: Text('row $i')),
            ]),
          ),
        ]),
      ),
    ));
  }

  Future<void> swipe(WidgetTester t, Offset by,
      {Offset at = const Offset(400, 400), double scale = 1}) async {
    final g = await t.createGesture(kind: PointerDeviceKind.trackpad);
    await g.panZoomStart(at);
    await t.pump();
    for (var i = 1; i <= 10; i++) {
      await g.panZoomUpdate(at, pan: by * (i / 10), scale: scale);
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.panZoomEnd();
    await t.pumpAndSettle();
  }

  testWidgets('two fingers sideways go back and forward, once a swipe',
      (t) async {
    await pump(t);
    await swipe(t, const Offset(400, 10));
    expect(went, ['back']);
    await swipe(t, const Offset(-400, 10));
    expect(went, ['back', 'forward']);
  });

  testWidgets('not a short one, a scroll, a pinch, or over a sideways list',
      (t) async {
    await pump(t);
    await swipe(t, const Offset(60, 0));
    await swipe(t, const Offset(150, -300));
    await swipe(t, const Offset(300, 0), scale: 1.4);
    await swipe(t, const Offset(-400, 0), at: const Offset(400, 50));
    expect(went, isEmpty);
  });

  testWidgets('not when System Settings has it off, but three fingers do',
      (t) async {
    await pump(t);
    twoFingers = false;
    await swipe(t, const Offset(400, 0));
    expect(went, isEmpty);
    for (final way in ['back', 'forward']) {
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
          SwipeBack.channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall('swiped', way)),
          (_) {});
    }
    expect(went, ['back', 'forward']);
  });

  testWidgets('the side buttons of a mouse', (t) async {
    await pump(t);
    for (final button in [kBackMouseButton, kForwardMouseButton, kPrimaryButton]) {
      final g = await t.startGesture(const Offset(400, 400),
          kind: PointerDeviceKind.mouse, buttons: button);
      await g.up();
    }
    expect(went, ['back', 'forward']);
  });
}
