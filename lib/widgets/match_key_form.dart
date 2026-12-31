import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'comicvine_key_dialog.dart';
import 'shop_dialog.dart';
import 'shop_parts.dart';

/// Where anyone with a (free) ComicVine account sees their API key.
const comicVineKeyUrl = 'https://comicvine.gamespot.com/api/';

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

/// Adds a ComicVine API key where a match needs one, and checks that ComicVine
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

  Future<void> _save() async {
    if (!await saveVineKey()) return;
    // The server restarts with the key, so the first tries can find it down,
    // or still the old one, which has no matching (412).
    for (var i = 0; i < 40; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted) return;
      try {
        await ref
            .read(apiClientProvider)
            .searchReviewVolumes(widget.query.isEmpty ? 'comics' : widget.query);
        if (mounted) widget.onDone();
        return;
      } on ApiException catch (e) {
        if (e.statusCode == 502 || e.statusCode == 429) {
          return vineFailed(apiErrorText(e));
        }
      } catch (_) {
        // Not up yet.
      }
    }
    vineFailed("The key is saved, but the server didn't start again. "
        'Check it on the Server page.');
  }

  @override
  Widget build(BuildContext context) {
    final c = ShopColors.watch(ref, context);
    final quiet = TextStyle(fontSize: 13, height: 1.4, color: c.t2);
    Widget step(String n, String text, Widget action) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(
                width: 22,
                child: Text(n,
                    style: TextStyle(
                        fontSize: 13,
                        height: 1.4,
                        fontWeight: FontWeight.w700,
                        color: c.tx))),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(text,
                        style: TextStyle(fontSize: 13, height: 1.4, color: c.tx)),
                    const SizedBox(height: 8),
                    action,
                  ]),
            ),
          ]),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
            'LCS looks series up on ComicVine, a free comics database, and '
            'needs a key of your own for it. Without one, your comics read the '
            'same and show the names and details in their files.',
            style: quiet),
        step(
            '1.',
            'Sign in or make a free account at ComicVine, and copy your API key.',
            ShopButton('Get a Key',
                onPressed: () => ref
                    .read(macServerClientProvider)
                    .openUrl(comicVineKeyUrl))),
        step(
          '2.',
          'Paste it here. The server restarts, which takes a few seconds.',
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 34,
                child: ShopField(
                  controller: vineKey,
                  hint: 'ComicVine API key',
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
        if (vineError case final e?)
          Padding(
            padding: const EdgeInsets.only(top: 12, left: 22),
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
