import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/shop_colors.dart';
import '../providers/mac_server_provider.dart';
import '../providers/providers.dart';
import '../services/api_client.dart';
import '../services/api_error.dart';
import 'shop_parts.dart';

/// Where anyone with a (free) ComicVine account sees their API key.
const comicVineKeyUrl = 'https://comicvine.gamespot.com/api/';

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

class _MatchKeyFormState extends ConsumerState<MatchKeyForm> {
  final _key = TextEditingController();
  bool _busy = false;
  late String? _error =
      widget.refused ? "ComicVine didn't accept the saved key." : null;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final key = _key.text.trim();
    if (key.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(macServerClientProvider).setComicVineKey(key);
    } catch (e) {
      debugPrint('match key: $e');
      return _fail("Couldn't save the key. Try again.");
    }
    if (!mounted) return;
    ref.invalidate(macHasKeyProvider);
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
          return _fail(apiErrorText(e));
        }
      } catch (_) {
        // Not up yet.
      }
    }
    _fail("The key is saved, but the server didn't start again. "
        'Check it on the Server page.');
  }

  void _fail(String text) {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = text;
    });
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
                  controller: _key,
                  hint: 'ComicVine API key',
                  enabled: !_busy,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _save(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            ShopButton(_busy ? 'Checking…' : 'Save',
                primary: true,
                height: 34,
                onPressed: _busy || _key.text.trim().isEmpty ? null : _save),
          ]),
        ),
        if (_error case final e?)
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
