import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'comicvine_key_dialog.dart';
import 'drawn_steps.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// [MatchKeyForm] by itself, over any page.
Future<void> showMatchKeyPanel(BuildContext context) => showShopPanel<void>(
      context,
      width: 560,
      child: Builder(
        builder: (context) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                const Expanded(child: ShopHeading('Fill In the Details')),
                ShopButton('Close', onPressed: () => Navigator.pop(context)),
              ]),
              const SizedBox(height: 14),
              MatchKeyForm(query: '', onDone: () => Navigator.pop(context)),
            ],
          ),
        ),
      ),
    );

/// Adds a ComicVine key where a match needs one, and checks that ComicVine
/// takes it. [query] is what the check looks up, so the lookup isn't wasted.
class MatchKeyForm extends ConsumerStatefulWidget {
  final String query;

  /// A saved key was refused: ask for another.
  final bool refused;
  final VoidCallback onDone;
  const MatchKeyForm(
      {super.key,
      required this.query,
      required this.onDone,
      this.refused = false});

  @override
  ConsumerState<MatchKeyForm> createState() => _MatchKeyFormState();
}

class _MatchKeyFormState extends ConsumerState<MatchKeyForm>
    with VineKeySaver {
  @override
  void initState() {
    super.initState();
    if (widget.refused) vineError = "ComicVine didn't accept the saved key.";
  }

  /// The server is taking long to start with the key.
  bool _starting = false;

  Future<void> _save() async {
    if (!await saveVineKey()) return;
    // The server restarts with the key, so the first tries can find it down,
    // or still the old one, which has no matching (412). While it is starting
    // that is no failure, however long a sleeping drive takes.
    for (var i = 0, waited = 0; i < 40; waited++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      if (ref.read(macServerProvider)?.state != 'starting') {
        i++;
      } else if (waited >= 10 && !_starting) {
        setState(() => _starting = true);
      }
      try {
        await ref
            .read(apiClientProvider)
            .searchReviewVolumes(widget.query.isEmpty ? 'comics' : widget.query);
        if (mounted) widget.onDone();
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 502 || e.statusCode == 429) {
          _starting = false;
          return vineFailed(apiErrorText(e));
        }
      } catch (_) {
        // Not up yet.
      }
    }
    _starting = false;
    vineFailed("The key is saved, but the server didn't start again. "
        'Check it on the Server page.');
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            'LCS looks your series up on ComicVine, a free comics database, '
            'and needs a free key of your own for it. Without one, your comics '
            'read the same and show what their files say.',
            style: quiet),
        const SizedBox(height: 16),
        VineKeySteps(
          field: Row(children: [
            Expanded(
              child: SizedBox(
                height: 34,
                child: ShopField(
                  controller: vineKey,
                  hint: 'ComicVine key',
                  semanticLabel: 'ComicVine key',
                  enabled: !vineBusy,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ShopButton(vineSaveLabel,
                primary: true,
                height: 34,
                onPressed: canSaveVineKey ? _save : null),
          ]),
        ),
        if (_starting)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(
                  'The key is saved. The server is still starting: a drive '
                  'that has to wake up can take a minute or two.',
                  style: quiet),
            ),
          ),
        if (vineError case final e?)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Semantics(
              liveRegion: true,
              child: Text(e,
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).colorScheme.error)),
            ),
          ),
      ],
    );
  }
}
