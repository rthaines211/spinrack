import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../config/spinrack_links.dart';
import '../providers/mac_server_provider.dart';
import '../providers/source_provider.dart';
import '../services/lcs_identity.dart';
import 'get_spinrack.dart' show CodeBox;
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Asks an LCS who it is. Tests override it.
final lcsIdLookupProvider = Provider<LcsIdLookup>((_) => fetchLcsId);

/// A code that opens this series in SpinRack, from the iPad's own camera.
Future<void> showSeriesCode(BuildContext context,
        {required String id, required String name}) =>
    showShopPanel<void>(context,
        width: 420, child: _SeriesCode(id: id, name: name));

class _SeriesCode extends ConsumerStatefulWidget {
  final String id, name;
  const _SeriesCode({required this.id, required this.name});

  @override
  ConsumerState<_SeriesCode> createState() => _SeriesCodeState();
}

class _SeriesCodeState extends ConsumerState<_SeriesCode> {
  late Future<Uint8List> _qr = _draw();

  Future<Uint8List> _draw() async {
    final mac = ref.read(macServerClientProvider);
    final server = await ref.read(lcsIdLookupProvider)(
        ref.read(activeSourceProvider).baseUrl);
    if (server == null) throw StateError('the server did not say who it is');
    return mac.qrCode(
        seriesCodeText(server: server, id: widget.id, name: widget.name));
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ShopHeading('Open ${widget.name} on iPad', size: 20),
          const SizedBox(height: 6),
          Text(
              'Point the camera of your iPad or iPhone at this code. It opens '
              'the series in SpinRack, or SpinRack in the App Store.',
              style: TextStyle(fontSize: 13, height: 1.4, color: c.t2)),
          const SizedBox(height: 14),
          Center(
            child: CodeBox(
                qr: _qr,
                onShow: () {},
                side: 240,
                onRetry: () => setState(() {
                      _qr = _draw();
                    }),
                instead: 'Check that the server is running.',
                label: 'QR code that opens ${widget.name}'),
          ),
          const SizedBox(height: 14),
          Text(
              'The code names this series and lets nobody in: the device has '
              'to be connected to this Mac already.',
              style: TextStyle(fontSize: 12, height: 1.4, color: c.t2)),
          const SizedBox(height: 18),
          Align(
            alignment: Alignment.centerRight,
            child: ShopButton('Close', onPressed: () => Navigator.pop(context)),
          ),
        ],
      ),
    );
  }
}
