import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/cloud_keys.dart';
import '../config/scheme.dart';
import '../models/server_source.dart';
import '../providers/cloud_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/new_look_provider.dart';
import '../providers/pro_provider.dart';
import '../providers/server_actions.dart';
import '../providers/source_provider.dart';
import '../screens/cloud_screens.dart';
import '../services/app_logger.dart';
import '../services/cloud/cloud_drive.dart';
import '../services/cloud/clouds.dart';
import 'look_controls.dart';
import 'look_theme.dart';
import 'network_drive_button.dart';
import 'pro_sheet.dart';

/// Whether the free server is in use, so that one more is part of Pro.
bool hasServer(List<ServerSource> sources) =>
    sources.any((s) => s.type != SourceType.local && s.baseUrl.isNotEmpty);

/// Whether another server may be added: the first is free. "On this iPad" is
/// not a server, so someone who started with an import still gets theirs.
bool mayAddServer(BuildContext context, WidgetRef ref) =>
    !hasServer(ref.read(sourceListProvider)) ||
    requirePro(context, ref, 
        reason: 'Keep all your servers in one app with Pro.',
        feature: ProFeature.servers);

/// "Open Dropbox", or a choice when this build can open more than one cloud.
/// Nothing when it can open none.
class CloudButton extends ConsumerWidget {
  const CloudButton({super.key});

  Future<void> _tap(BuildContext context, WidgetRef ref) async {
    if (!mayAddServer(context, ref)) return;
    final types = cloudTypes;
    final type = types.length == 1
        ? types.single
        : await showLookSheet<SourceType>(
            context,
            (sheet) => LookSheet(
              title: 'Open a cloud drive',
              child: Column(children: [
                const LookRule(),
                for (final t in types)
                  LookRow(t.label,
                      icon: Icons.cloud_outlined,
                      onTap: () => Navigator.pop(sheet, t)),
              ]),
            ),
          );
    if (type != null && context.mounted) await addCloud(context, ref, type);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final types = cloudTypes;
    if (types.isEmpty) return const SizedBox.shrink();
    final label = types.length == 1
        ? 'Open ${types.single.label}'
        : 'Open a cloud drive';
    void tap() => _tap(context, ref);
    return ref.watch(newLookProvider)
        ? LookPlainButton(label,
            icon: Icons.cloud_outlined,
            tag: hasServer(ref.watch(sourceListProvider)) &&
                    !ref.watch(proProvider)
                ? 'Pro'
                : null,
            onTap: tap)
        : OutlinedButton.icon(
            icon: Icon(Icons.cloud_outlined, color: context.scheme.t2),
            label: Text(label, style: TextStyle(color: context.scheme.tx)),
            onPressed: tap,
          );
  }
}

/// Runs a sign-in, and says what went wrong. Null for that, and when the
/// person changed their mind.
Future<SignedInCloud?> _signIn(BuildContext context, SourceType type, String id,
    CloudWebSession session) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    return await signInToCloud(session, type, id);
  } catch (e) {
    AppLogger.instanceOrNull?.http(
        level: LogLevel.warn,
        message: 'cloud sign-in failed',
        context: {'cloud': type.name, 'error': e.toString()});
    if (messenger.mounted) {
      messenger.showSnackBar(noteBar(
          messenger.context,
          e is CloudException && e.problem == CloudProblem.network
              ? cloudProblemText(e.problem, type.label)
              : e is CloudException && e.problem == CloudProblem.signIn
                  ? '${type.label} didn\'t let SpinRack see your files. Sign '
                      'in again and allow it, with any box ticked.'
                  : 'Couldn\'t sign in to ${type.label}. Try again.',
          bad: true));
    }
    return null;
  }
}

/// Sign in, pick the folder, and the Library opens on it.
Future<void> addCloud(
    BuildContext context, WidgetRef ref, SourceType type) async {
  final navigator = Navigator.of(context);
  final actions = ref.read(serverActionsProvider);
  final go = ref.read(navigationProvider.notifier);
  final id = actions.nextCloudId();
  final cloud =
      await _signIn(context, type, id, ref.read(cloudWebSessionProvider));
  if (cloud == null || !navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/cloud/folder'),
    builder: (_) => CloudFolderPage(
      drive: cloud.drive,
      cloud: type.label,
      onPick: (folder) async {
        await actions.addCloud(
            id: id,
            type: type,
            account: cloud.account,
            folder: folder,
            tokens: cloud.tokens);
        go.go(NavDestination.library);
        if (navigator.mounted) navigator.popUntil((r) => r.isFirst);
      },
    ),
  ));
}

/// Another folder of [source] as its library.
Future<void> changeCloudFolder(
    BuildContext context, WidgetRef ref, ServerSource source) async {
  final navigator = Navigator.of(context);
  final actions = ref.read(serverActionsProvider);
  final go = ref.read(navigationProvider.notifier);
  await navigator.push(MaterialPageRoute<void>(
    settings: const RouteSettings(name: '/cloud/folder'),
    builder: (_) => CloudFolderPage(
      drive: Clouds.of(source).drive,
      cloud: source.type.label,
      onPick: (folder) async {
        actions.setCloudFolder(source, folder).ignore();
        go.go(NavDestination.library);
        navigator.popUntil((r) => r.isFirst);
      },
    ),
  ));
}

/// Signs in to [source] again. Another account's files are other comics, so
/// that is refused.
Future<void> signInToCloudAgain(
    BuildContext context, WidgetRef ref, ServerSource source) async {
  if (source.type == SourceType.networkDrive) {
    return editNetworkDrive(context, ref, source);
  }
  final messenger = ScaffoldMessenger.of(context);
  final actions = ref.read(serverActionsProvider);
  final cloud = await _signIn(
      context, source.type, source.id, ref.read(cloudWebSessionProvider));
  if (cloud == null) return;
  final same = cloud.account.label == source.username;
  if (same) {
    await actions.signedInAgain(source, cloud.tokens);
  } else {
    cloud.drive.revoke().ignore();
  }
  if (!messenger.mounted) return;
  messenger.showSnackBar(noteBar(
      messenger.context,
      same
          ? 'Signed in to ${source.type.label}.'
          : 'That is another ${source.type.label} account. Sign in as '
              '${source.username}, or add it as a new server.',
      bad: !same));
}
