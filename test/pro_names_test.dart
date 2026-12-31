import 'dart:io';

import 'package:comic_reader_app/config/cloud_keys.dart';
import 'package:comic_reader_app/models/server_source.dart';
import 'package:comic_reader_app/widgets/pro_sheet.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app and the App Store name what Pro unlocks alike, in one order',
      () {
    // The App Store build opens Dropbox.
    final keys = cloudKeys;
    cloudKeys = const {SourceType.dropbox: 'key'};
    addTearDown(() => cloudKeys = keys);

    final lines =
        File('fastlane/metadata/en-US/description.txt').readAsLinesSync();
    final listed = lines
        .skip(lines.indexOf('SPINRACK PRO') + 1)
        .takeWhile((l) => l.isNotEmpty)
        .where((l) => l.startsWith('• '))
        .map((l) => l.substring(2))
        .toList();

    expect(listed, [
      for (final f in proFeatures) startsWith(proFeatureName(f)),
    ]);
  });

  test('without a cloud, more servers is about servers only', () {
    expect(proFeatureName(ProFeature.servers), 'More than one server');
  });
}
