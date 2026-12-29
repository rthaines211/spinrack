import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/platform.dart';

const _channel = MethodChannel('app.comic_reader/scan');

/// Whether the QR code LCS shows can be scanned: iPhone and iPad only
/// (`ServerCodeScanner.swift`). The address can always be typed.
bool get canScanServerCode => !isAndroid && !isMac;

/// Opens the camera and gives the text of the QR code it sees, null on
/// Cancel. Throws a [PlatformException]: `denied` when camera access is off
/// for the app, any other code when there is no camera to use.
final serverCodeScannerProvider = Provider<Future<String?> Function()>(
    (ref) => () => _channel.invokeMethod<String>('scanCode'));

/// This app's page in Settings, where camera access is.
Future<void> openCameraSettings() => _channel.invokeMethod('openSettings');
