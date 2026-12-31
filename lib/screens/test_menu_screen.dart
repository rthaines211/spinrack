import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/flavor.dart';
import '../config/scheme.dart';
import '../providers/pro_provider.dart';
import '../providers/providers.dart';
import '../services/pro_test_states.dart';
import '../widgets/look_controls.dart';
import '../widgets/look_settings.dart' show LookGroup;
import '../widgets/look_theme.dart' show noteBar;

/// Personal build only (Settings, "Pro and offers"): the test app has Pro and
/// makes no offers, so this makes it act like the App Store app, and puts
/// every free try and offer where a check needs it.
class TestMenuScreen extends ConsumerStatefulWidget {
  const TestMenuScreen({super.key});

  @override
  ConsumerState<TestMenuScreen> createState() => _TestMenuScreenState();
}

class _TestMenuScreenState extends ConsumerState<TestMenuScreen> {
  void _say(String text) => ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(noteBar(context, text));

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(sharedPrefsProvider);
    final acts = prefs.getBool(actAsStoreKey) ?? false;
    return Scaffold(
      backgroundColor: context.scheme.bg,
      appBar: AppBar(title: const Text('Pro and offers')),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.paddingOf(context).bottom + 28),
        children: [
          LookGroup('This app', children: [
            LookSwitchRow('Act like the App Store app',
                subtitle: 'From the next launch. Close SpinRack and open it '
                    "again. Buying doesn't work here, only the offers and "
                    'locks.',
                value: acts, onChanged: (on) async {
              await prefs.setBool(actAsStoreKey, on);
              if (mounted) setState(() {});
            }),
            if (isStore)
              LookSwitchRow('Pro unlocked',
                  value: ref.watch(proProvider),
                  onChanged: ref.read(proProvider.notifier).setForTesting),
          ]),
          LookGroup('Start from', children: [
            for (final state in ProTestState.values)
              LookRow(state.title, subtitle: state.note, onTap: () async {
                await state.apply(prefs);
                if (mounted) {
                  _say(isStore
                      ? '${state.title}: set.'
                      : '${state.title}: set. It shows once the app acts like '
                          'the App Store app.');
                }
              }),
          ]),
        ],
      ),
    );
  }
}
