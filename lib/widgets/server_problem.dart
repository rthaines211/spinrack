import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_theme.dart';
import '../config/scheme.dart';
import '../models/scan_status.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_server_provider.dart';
import '../providers/navigation_provider.dart';
import '../providers/providers.dart';
import '../providers/scan_status_provider.dart';
import '../services/mac_server.dart';
import 'shop_parts.dart';

enum ServerProblemKind { offline, port, crash, other, repaired, scan, review }

/// One row under "Needs attention"; its [kind] decides the button.
class ServerProblem {
  final ServerProblemKind kind;
  final String title;
  final String? line;
  final int? suggestedPort;
  final String? noticeId;
  const ServerProblem(this.kind, this.title,
      {this.line, this.suggestedPort, this.noticeId});
}

/// What needs fixing, most urgent first; empty when all is well. [scan] adds
/// what the server itself says: a file it had to repair, a scan that failed.
List<ServerProblem> serverProblems(MacServerStatus s, int reviewCount,
    {ScanStatus? scan}) {
  final offline = [
    for (final f in s.folders)
      if (!f.online)
        ServerProblem(ServerProblemKind.offline, '${f.path} is offline',
            line: switch (s.state) {
              'offline' =>
                'Connect it, then retry. No comics are being served.',
              'stopped' => 'Connect it, then retry.',
              _ => "Its series stay listed, but their issues don't open until "
                  "it's back. Your other folders are still being served.",
            }),
  ];
  final stopped = s.state == 'stopped' && s.folders.isNotEmpty;
  return [
    ...offline,
    if (s.suggestedPort case final port?)
      ServerProblem(ServerProblemKind.port, s.detail, suggestedPort: port)
    else if (s.problem == 'crash')
      ServerProblem(ServerProblemKind.crash, 'The server stopped unexpectedly',
          line: s.detail)
    else if (stopped && s.detail.isNotEmpty)
      ServerProblem(ServerProblemKind.other, s.detail),
    for (final n in scan?.notices ?? const <ServerNotice>[])
      ServerProblem(ServerProblemKind.repaired, n.title,
          line: n.text, noticeId: n.id),
    if (scan != null && !scan.isBusy && scan.lastScanError.isNotEmpty)
      ServerProblem(ServerProblemKind.scan, 'The last scan failed',
          line: scan.lastScanError),
    if (reviewCount > 0)
      ServerProblem(
          ServerProblemKind.review,
          reviewCount == 1
              ? '1 series needs a look'
              : '$reviewCount series need a look'),
  ];
}

/// What is wrong and the button that helps. First run shows it too, with
/// [tryAgain]: there is no Restart beside it there.
class ServerProblemRow extends ConsumerWidget {
  final ServerProblem problem;
  final bool tryAgain;
  const ServerProblemRow(
      {super.key, required this.problem, this.tryAgain = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sc = context.scheme;
    final mac = ref.read(macServerClientProvider);
    final p = problem;
    final (label, onPressed) = switch (p.kind) {
      ServerProblemKind.offline => ('Retry', mac.retry),
      ServerProblemKind.port => (
          'Use port ${p.suggestedPort}',
          () async {
            await mac.setPort(p.suggestedPort!);
            await mac.start();
          }
        ),
      ServerProblemKind.crash ||
      ServerProblemKind.other =>
        ('Show Logs', mac.showLogs),
      ServerProblemKind.repaired => (
          'OK',
          () async {
            try {
              await ref.read(apiClientProvider).dismissNotice(p.noticeId!);
            } catch (_) {
              // Still there: the row stays, to press again.
            }
            ref.invalidate(macScanProvider);
          }
        ),
      ServerProblemKind.scan => (
          'Scan Again',
          () => ref.read(scanStatusProvider.notifier).startScan()
        ),
      ServerProblemKind.review => (
          'Review',
          () async =>
              ref.read(navigationProvider.notifier).go(NavDestination.review)
        ),
    };
    final review = p.kind == ServerProblemKind.review;
    return Row(children: [
      Icon(review ? Icons.inbox_outlined : Icons.warning_amber_rounded,
          size: 18,
          color: review
              ? sc.t2
              : sc.dark
                  ? AppTheme.amber
                  : const Color(0xFF8A5A00)),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.title,
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: sc.tx)),
            if (p.line case final line? when line.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(line, style: TextStyle(fontSize: 12, color: sc.t2)),
              ),
          ],
        ),
      ),
      const SizedBox(width: 12),
      ShopButton(label, onPressed: onPressed),
      if (tryAgain &&
          (p.kind == ServerProblemKind.crash ||
              p.kind == ServerProblemKind.other)) ...[
        const SizedBox(width: 8),
        ShopButton('Try Again', onPressed: mac.restart),
      ],
    ]);
  }
}
