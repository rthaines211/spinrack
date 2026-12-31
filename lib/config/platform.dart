import 'dart:io' show Directory, Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

/// True on Android. Read this, not `Platform.isAndroid`, so tests can flip it
/// (like `isStore`; only tests assign it). `flutter test` runs on the host,
/// so the suite sees false: the iOS behaviour.
bool isAndroid = !kIsWeb && Platform.isAndroid;

/// True on macOS. Read this, not `Platform.isMacOS`, so tests can flip it;
/// `flutter_test_config.dart` sets it false so the suite stays iOS.
bool isMac = !kIsWeb && Platform.isMacOS;

/// Where the app keeps its data (mirror, covers, downloads, logs). The Mac
/// app isn't sandboxed, so its documents directory is the user's real
/// ~/Documents (a TCC prompt, and clutter): it uses Application Support.
Future<Directory> appDataDirectory() =>
    isMac ? getApplicationSupportDirectory() : getApplicationDocumentsDirectory();

/// Whether panels can be found on the device (the Core ML model behind the
/// `app.comic_reader/panels` channel: iOS, and the Mac, which compiles the
/// same `ios/Runner/PanelBridge.swift` and model). Off on Android until the
/// model is ported; sources without server sidecars then offer no Panels zoom.
/// Off on macOS 13 too, which LCS runs on: the model (Core ML 7) needs macOS 14.
bool get onDevicePanels => !isAndroid && !(isMac && macOSMajor < 14);

/// macOS's major version, from "Version 13.7.8 (Build …)". One that can't be
/// read counts as new. Tests assign it.
int macOSMajor = macOSMajorOf(kIsWeb ? '' : Platform.operatingSystemVersion);

int macOSMajorOf(String version) => int.tryParse(RegExp(r'\d+').firstMatch(version)?[0] ?? '') ?? 99;

/// Whether the reader offers zoom by panels (and balloons) for a comic, from a
/// Gutter server ([gutter]) or another source. A Mac that can't find panels
/// itself offers none: LCS has none to send.
bool offersZoom({required bool gutter}) => isMac ? onDevicePanels : gutter || onDevicePanels;

/// The store the Pro unlock is bought from, for user-facing copy.
String get storeName => isAndroid ? 'Google Play' : 'the App Store';

/// Picks the store in a translated line, where its name can change form.
String get storeKey => isAndroid ? 'play' : 'apple';
