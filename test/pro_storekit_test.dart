import 'dart:convert';
import 'dart:io';

import 'package:comic_reader_app/services/pro_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// `make pro-tests` buys what ios/RunnerTests/Pro.storekit sells.
void main() {
  test('the test store sells the app\'s Pro, once and for its price', () {
    final store = jsonDecode(
        File('ios/RunnerTests/Pro.storekit').readAsStringSync()) as Map;
    final pro = (store['products'] as List).single as Map;
    expect(pro['productID'], proProductId);
    expect(pro['type'], 'NonConsumable');
    expect(pro['displayPrice'], '12.99');
    expect(File('ios/RunnerTests/ProPurchaseTests.swift').readAsStringSync(),
        contains('"$proProductId"'));
  });

  test('only the tests have it: it never ships in the app', () {
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final having = [
      for (final m in RegExp(r'\t\t(\w+) /\* Resources \*/ = \{\n.*?\n\t\t\};',
              dotAll: true)
          .allMatches(project))
        if (m[0]!.contains('Pro.storekit in Resources')) m[1],
    ];
    expect(having, ['331C807F294A63A400263BE5'], reason: 'RunnerTests');
  });
}
