import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../config/layout_breakpoint.dart';
import '../config/platform.dart';
import '../models/server_source.dart';

/// Where problems and ideas go: the public list of the app's source.
const _issues = 'https://github.com/rthaines211/spinrack/issues/new';

/// An address for people with no GitHub account. Empty for now: "Write an
/// email" shows once there is one. Mutable only for tests.
String feedbackEmail = '';

/// "1.3.0 (19)", or empty when the platform doesn't say.
final appVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    return '${info.version} (${info.buildNumber})';
  } catch (_) {
    return '';
  }
});

/// What goes with feedback, a line each, shown before anything is sent. Never
/// an address, a login, a comic's name or an error from a log.
List<String> feedbackDetails(
        {required String version, required SourceType source, String? system}) =>
    [
      'SpinRack ${version.isEmpty ? '(version not known)' : version}',
      '${LayoutBreakpoint.deviceNoun}, ${isAndroid ? 'Android' : 'iOS'} '
          '${_system(system ?? Platform.operatingSystemVersion)}',
      'Comics from: ${source == SourceType.local ? 'this device' : source.label}',
    ];

/// "Version 18.2 (Build 22C152)" as iOS says it, without the words.
String _system(String text) =>
    RegExp(r'\d+(\.\d+)*').firstMatch(text)?.group(0) ?? text;

String _body(List<String> details) =>
    'What happened, or what would you like?\n\n\n\n---\n${details.join('\n')}';

/// GitHub's form, filled in. Nothing is posted until the person does it there.
Uri feedbackPage(List<String> details) =>
    Uri.parse('$_issues?body=${Uri.encodeComponent(_body(details))}');

/// A new email in the person's own mail app, for them to send.
Uri feedbackMail(List<String> details) =>
    Uri.parse('mailto:$feedbackEmail?subject=SpinRack'
        '&body=${Uri.encodeComponent(_body(details))}');

/// Opens [address] outside the app. False when nothing could.
final openOutsideProvider = Provider<Future<bool> Function(Uri address)>(
    (ref) => (address) async {
          try {
            return await const MethodChannel('app.comic_reader/open_url')
                    .invokeMethod<bool>('open', '$address') ??
                false;
          } catch (_) {
            return false; // Android has no such channel yet
          }
        });
