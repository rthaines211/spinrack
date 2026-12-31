import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_library_provider.dart';
import '../providers/mac_offline.dart';
import '../providers/mac_server_provider.dart';
import '../providers/scan_status_provider.dart';
import 'mac_actions.dart';
import 'scan_report.dart';
import 'shop_parts.dart';

/// Which files count as comics.
const noComicsLine = 'LCS lists CBZ, CBR, CB7, CBT and PDF files, and ePUBs '
    'whose pages are pictures.';

/// The comics folders were scanned and gave nothing: what LCS looks for, a way
/// to see the folder it looked in, and to have it look again.
class NoComicsFound extends ConsumerWidget {
  /// First run has a step for the folders.
  final bool addFolder;
  const NoComicsFound({super.key, this.addFolder = true});

  Future<void> _show(BuildContext context, WidgetRef ref,
      List<String> folders) async {
    final mac = ref.read(macServerClientProvider);
    if (folders.length == 1) return mac.revealInFinder(folders.single);
    final box = context.findRenderObject()! as RenderBox;
    final path = await showShopMenu<String>(
        context, box.localToGlobal(box.size.bottomLeft(const Offset(0, 4))), [
      for (final f in folders) ShopMenuItem(f, f),
    ]);
    if (path != null) await mac.revealInFinder(path);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ShopColors.watch(ref, context);
    final folders = [
      for (final f in ref.watch(macFoldersProvider))
        if (f.online) f.path,
    ];
    final up = ref.watch(macServerProvider.select((s) => s?.isUp ?? false));
    final scan = ref.watch(scanStatusProvider.select((s) => s.phase));
    final scanning = scan == ScanPhase.scanning ||
        ref.watch(macServerProvider.select((s) => s?.state == 'scanning'));
    final canSay =
        ref.watch(macScanProvider.select((s) => s.value?.saysWhy ?? false));
    final quiet = TextStyle(fontSize: 13.5, height: 1.4, color: c.t2);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const ShopHeading('No comics found', size: 20),
            const SizedBox(height: 10),
            if (folders.isNotEmpty) ...[
              Text(
                  folders.length == 1
                      ? 'LCS looked in ${folders.single} and found none it can '
                          'read.'
                      : 'LCS looked in your ${folders.length} folders and found '
                          'none it can read.',
                  textAlign: TextAlign.center,
                  style: quiet),
              const SizedBox(height: 4),
            ],
            Text(noComicsLine, textAlign: TextAlign.center, style: quiet),
            const SizedBox(height: 16),
            Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  ShopButton(scanning ? 'Scanning…' : 'Scan Again',
                      primary: true,
                      onPressed: up && !scanning
                          ? ref.read(scanStatusProvider.notifier).startScan
                          : null),
                  if (folders.isNotEmpty)
                    Builder(
                        builder: (context) => ShopButton('Show in Finder',
                            onPressed: () => _show(context, ref, folders))),
                  if (addFolder)
                    ShopButton('Add Folder…',
                        onPressed: () => addComicsFolder(context)),
                ]),
            if (scan == ScanPhase.error) ...[
              const SizedBox(height: 10),
              Text("Couldn't scan. Try again.", style: quiet),
            ],
            if (canSay) ...[
              const SizedBox(height: 14),
              ShopLink("Why isn't a comic here?",
                  tooltip: 'Choose a comic or a folder to find out',
                  onTap: () => askWhyNotListed(context, ref)),
            ],
          ]),
        ),
      ),
    );
  }
}
