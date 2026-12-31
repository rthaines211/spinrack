import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The lowest iOS the app installs on. It stands in five places, and Xcode only
/// warns when they differ.
const lowest = 17;

void main() {
  test('every iOS target asks for the same iOS', () {
    final podfile = File('ios/Podfile').readAsStringSync();
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final asked = [
      ...RegExp(r"platform :ios, '([\d.]+)'").allMatches(podfile),
      ...RegExp(r"'IPHONEOS_DEPLOYMENT_TARGET'\] = '([\d.]+)'")
          .allMatches(podfile),
      ...RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = ([\d.]+);').allMatches(project),
    ].map((m) => m[1]).toList();
    expect(asked.length, greaterThanOrEqualTo(5));
    expect(asked.toSet(), {'$lowest.0'});
  });

  // Core ML says which iOS a model needs with its specification version: 7 is
  // iOS 16, 8 is iOS 17, 9 is iOS 18. A model made for a newer iOS than the app
  // asks for would leave guided zoom without panels on the older ones.
  test('the panel model runs on the lowest iOS', () {
    final model = File('ios/Runner/PanelDetector.mlpackage/Data/'
            'com.apple.CoreML/model.mlmodel')
        .readAsBytesSync();
    expect(model[0], 0x08, reason: 'the file starts with its version');
    expect(model[1] + 9, lessThanOrEqualTo(lowest));
  });
}
