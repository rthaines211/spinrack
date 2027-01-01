import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/scheme.dart';
import '../providers/mac_lookups_provider.dart';
import '../providers/mac_server_provider.dart';
import '../services/comicvine_key.dart';
import 'drawn_steps.dart';

/// Makes the client for one check of a ComicVine key. Tests override it.
final vineHttpProvider =
    Provider<http.Client Function()>((_) => http.Client.new);

/// Checks and saves a ComicVine key, for the forms that ask for one: first
/// run, Settings and matching. A key ComicVine refuses is never saved, so it
/// can't take the place of one that works.
mixin VineKeySaver<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  final vineKey = TextEditingController();
  bool vineBusy = false;
  String? vineError;

  /// The key ComicVine gave no answer about: saving it again skips the check.
  String? _unchecked;

  String get _typed => pickVineKey(vineKey.text);
  bool get canSaveVineKey => !vineBusy && _typed.isNotEmpty;

  /// The save button's words.
  String get vineSaveLabel => vineBusy
      ? 'Checking…'
      : _unchecked != null && _unchecked == _typed
          ? 'Save Anyway'
          : 'Save';

  @override
  void dispose() {
    vineKey.dispose();
    super.dispose();
  }

  /// Whether the typed key is saved now. If not, [vineError] says why. The
  /// form stays busy after a save: it closes, or has more to do.
  Future<bool> saveVineKey() async {
    if (!canSaveVineKey) return false;
    final key = _typed;
    final mac = ref.read(macServerClientProvider);
    final anyway = _unchecked == key;
    setState(() {
      vineBusy = true;
      vineError = null;
    });
    if (!anyway) {
      final client = ref.read(vineHttpProvider)();
      final answer = await checkComicVineKey(client, key);
      client.close();
      if (!mounted) return false; // cancelled: nothing is saved
      switch (answer) {
        case VineAnswer.refused:
          vineFailed("ComicVine doesn't know this key. Copy it again from "
              'your ComicVine page.');
          return false;
        case VineAnswer.none:
          _unchecked = key;
          vineFailed("ComicVine didn't answer, so LCS can't check the key. "
              'Try again later, or save it unchecked.');
          return false;
        case VineAnswer.accepted:
      }
    }
    try {
      await mac.setComicVineKey(key);
    } catch (e) {
      debugPrint('comicvine key: saving failed');
      vineFailed("Couldn't save the key. Try again.");
      return false;
    }
    if (!mounted) return false;
    ref.invalidate(macHasKeyProvider);
    ref.invalidate(macLookupsProvider);
    return true;
  }

  void vineFailed(String text) {
    if (!mounted) return;
    setState(() {
      vineBusy = false;
      vineError = text;
    });
  }
}

/// Asks for a ComicVine key, and closes once one is saved.
class ComicVineKeyDialog extends ConsumerStatefulWidget {
  const ComicVineKeyDialog({super.key});

  @override
  ConsumerState<ComicVineKeyDialog> createState() => _ComicVineKeyDialogState();
}

class _ComicVineKeyDialogState extends ConsumerState<ComicVineKeyDialog>
    with VineKeySaver {
  Future<void> _save() async {
    if (!await saveVineKey() || !mounted) return;
    // The menu bar can have opened something over it, or closed it.
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    route.isCurrent
        ? Navigator.pop(context)
        : Navigator.of(context).removeRoute(route);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        backgroundColor: context.scheme.s1,
        title: const Text('ComicVine Key'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  'Fills in who published and made your series, and when. The '
                  'server restarts once with the key.',
                  style: TextStyle(fontSize: 13, color: context.scheme.t2)),
              const SizedBox(height: 16),
              VineKeySteps(field: TextField(
                controller: vineKey,
                enabled: !vineBusy,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                style: TextStyle(color: context.scheme.tx),
                decoration: InputDecoration(
                    hintText: 'ComicVine key',
                    errorText: vineError,
                    errorMaxLines: 3),
                onChanged: (_) => setState(() => vineError = null),
                onSubmitted: (_) => _save(),
              )),
            ],
          )),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: canSaveVineKey ? _save : null,
              child: Text(vineSaveLabel)),
        ],
      );
}
