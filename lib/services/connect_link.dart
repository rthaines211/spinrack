import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart' show navigatorKey;
import '../models/server_source.dart';
import '../providers/navigation_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../providers/server_actions.dart';
import '../providers/source_provider.dart';
import '../screens/onboarding_screen.dart';
import '../widgets/cloud_button.dart';
import '../widgets/pro_sheet.dart';

/// "Open" at the top of LCS's welcome page in Safari: `lcs://connect?url=…`,
/// the same link as in its scan code. Opens the server form with the address
/// filled in, or the server itself when it's here already.
///
/// Any web page can send one. So nothing is asked of that address before the
/// person has seen it and taps Connect, no saved login goes to it, and a
/// password in the link is left out.
Future<void> openConnectLink(ProviderContainer container, String link) async {
  final url = scannedServer(link)?.url;
  final navigator = navigatorKey.currentState;
  if (url == null || navigator == null) return;
  navigator.popUntil((r) => r.isFirst);

  final asked = ServerSource(
      id: '',
      name: '',
      type: SourceType.custom,
      baseUrl: url,
      authType: AuthType.none);
  final sources = container.read(sourceListProvider);
  final known = sources
      .where((s) => s.baseUrl.isNotEmpty && sameServer(s, asked))
      .firstOrNull;
  if (known != null) {
    container.read(activeSourceIdProvider.notifier).select(known.id);
    container.read(navigationProvider.notifier).go(NavDestination.library);
    return;
  }
  if (hasServer(sources) && !container.read(proProvider)) {
    await showProSheet(navigator.overlay!.context,
        reason: moreServersArePro, feature: ProFeature.servers);
    return;
  }
  final first = container.read(activeSourceProvider).baseUrl.isEmpty;
  await navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/onboarding/server'),
    builder: (_) => Consumer(
      builder: (ctx, ref, _) => OnboardingScreen(
        address: url,
        onConnected: (found) async {
          if (first) {
            // As a first launch saves it (see FreeShelfScreen).
            await ref.read(serverConfigProvider).setServerUrl(found.baseUrl);
            ref.read(sourceListProvider.notifier).setDefaultServer(found);
          } else {
            await ref.read(serverActionsProvider).save(found: found);
          }
          if (ctx.mounted) Navigator.of(ctx).popUntil((r) => r.isFirst);
        },
      ),
    ),
  ));
}
