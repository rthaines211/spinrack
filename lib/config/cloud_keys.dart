import '../models/server_source.dart';
import 'platform.dart';

/// The ids SpinRack is registered under with each cloud, from `Makefile.local`
/// (`docs/cloud/registering.md`). Public by design: signing in uses PKCE, and
/// there is no secret. A cloud with no id isn't offered.
Map<SourceType, String> cloudKeys = const {
  SourceType.dropbox: String.fromEnvironment('DROPBOX_APP_KEY'),
  SourceType.oneDrive: String.fromEnvironment('ONEDRIVE_CLIENT_ID'),
  SourceType.googleDrive: String.fromEnvironment('GOOGLE_CLIENT_ID'),
};

/// The clouds this build can open. iPhone and iPad only: the sign-in page is
/// Apple's.
List<SourceType> get cloudTypes => isAndroid || isMac
    ? const []
    : [
        for (final MapEntry(:key, :value) in cloudKeys.entries)
          if (value.isNotEmpty) key,
      ];
