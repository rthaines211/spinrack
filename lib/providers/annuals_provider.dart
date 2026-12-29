import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'providers.dart';

/// Whether annuals count toward finishing a series. On unless the user turns
/// it off in Settings; kept on the device.
final countAnnualsProvider =
    NotifierProvider<CountAnnualsNotifier, bool>(CountAnnualsNotifier.new);

class CountAnnualsNotifier extends Notifier<bool> {
  static const _key = 'count_annuals';

  @override
  bool build() => ref.watch(sharedPrefsProvider).getBool(_key) ?? true;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_key, on);
  }
}
