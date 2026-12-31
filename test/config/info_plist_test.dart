import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the comics it can be asked to open are ones it knows', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final opens = RegExp(r'<key>CFBundleDocumentTypes</key>\s*<array>(.*?)\n\t</array>',
            dotAll: true)
        .firstMatch(plist)!
        .group(1)!;
    for (final type in [
      'com.ryanhaines.gutter.cbz', 'com.ryanhaines.gutter.cbr', //
    ]) {
      expect(opens, contains('<string>$type</string>'));
      expect(
          plist,
          contains(RegExp('<key>UTTypeIdentifier</key>\\s*'
              '<string>${RegExp.escape(type)}</string>')));
    }
    // Another comic app can give a CBZ a name of its own; it is still a zip.
    expect(opens, contains('<string>public.zip-archive</string>'));
    // Read where they are: with false, iOS would leave a second copy of each.
    expect(plist,
        contains(RegExp(r'<key>LSSupportsOpeningDocumentsInPlace</key>\s*<true/>')));
  });

  test('ATS allows plain-http self-hosted servers', () {
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final ats = RegExp(r'<key>NSAppTransportSecurity</key>\s*<dict>(.*?)</dict>', dotAll: true)
        .firstMatch(plist)!
        .group(1)!;
    expect(ats, matches(RegExp(r'<key>NSAllowsArbitraryLoads</key>\s*<true/>')));
    // Any other ATS key makes iOS ignore NSAllowsArbitraryLoads.
    expect(RegExp(r'<key>').allMatches(ats), hasLength(1));
  });

  test('Save Image in the share sheet has its permission text', () {
    // Stats and Clip a panel share a picture; iOS closes an app that saves one
    // to Photos without this.
    expect(File('ios/Runner/Info.plist').readAsStringSync(),
        matches(RegExp(r'<key>NSPhotoLibraryAddUsageDescription</key>\s*<string>[^<]+</string>')));
  });
}
