import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:comic_reader_app/widgets/privacy_sheet.dart';

void main() {
  testWidgets('privacy sheet shows the policy and where it lives',
      (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: PrivacySheet())));
    expect(find.textContaining('collects no data'), findsOneWidget);
    expect(find.textContaining(privacyPolicyUrl), findsOneWidget);
  });

  test('PRIVACY.md carries the same policy text', () {
    // App Store Connect links to PRIVACY.md; the in-app sheet must not drift.
    expect(File('PRIVACY.md').readAsStringSync(), contains(privacyPolicyText));
    expect(
        File('PRIVACY.md').readAsStringSync(), contains(macPrivacyPolicyText));
  });

  test("LCS's text names what goes online, and what Claude may change", () {
    for (final s in [
      'LCS collects no data',
      'GitHub',
      'ComicVine',
      'Anthropic',
      'add series to your queues',
      'can change the details in your comic files',
      'off at first, lets Claude see comic pages',
      'a picture of it goes to Anthropic',
    ]) {
      expect(macPrivacyPolicyText, contains(s));
    }
  });
}
