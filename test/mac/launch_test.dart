import 'dart:io';

import 'package:comic_reader_app/providers/mac_first_run_provider.dart';
import 'package:comic_reader_app/services/mac_launch.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Null until the server's first status, like the real one.
class _FirstRun extends MacFirstRunNotifier {
  @override
  bool? build() => null;
  void say(bool? v) => state = v;
}

void main() {
  testWidgets('what can wait waits for the first page, and runs once', (tester) async {
    final calls = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('app.spinrack/window'), (c) async {
      calls.add(c.method);
      return null;
    });
    final container = ProviderContainer(
        overrides: [macFirstRunProvider.overrideWith(_FirstRun.new)]);
    addTearDown(container.dispose);
    var ran = 0;
    whenMacUsable(container, () => ran++);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect((ran, calls.length), (0, 0), reason: 'no status from the server yet');

    final first = container.read(macFirstRunProvider.notifier) as _FirstRun;
    first.say(false);
    expect(ran, 0, reason: 'not before its frame');
    await tester.pump();
    expect(ran, 1);
    expect(calls, ['usable']);

    first.say(true);
    await tester.pump();
    expect((ran, calls.length), (1, 1));
  });

  test('nothing before the first page runs a program and waits for it', () {
    final main = File('lib/main.dart').readAsStringSync();
    expect(main, isNot(contains('runSync')));
    expect(main.indexOf('macMemoryBytes()'), greaterThan(main.indexOf('runApp(')));
  });
}
