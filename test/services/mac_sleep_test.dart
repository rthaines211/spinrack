import 'package:comic_reader_app/services/mac_sleep.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const laptop = '''
Battery Power:
 Sleep On Power Button 1
 lowpowermode         0
 standby              1
 ttyskeepawake        1
 hibernatemode        3
 powernap             0
 displaysleep         2
 tcpkeepalive         1
 sleep                1
 disksleep            10
AC Power:
 Sleep On Power Button 1
 standby              1
 displaysleep         10
 womp                 1
 sleep                0
 disksleep            10
''';

  test('a laptop that stays awake on power', () {
    expect(macSleepOf(laptop), (sleeps: false, laptop: true));
  });
  test('a laptop that does not', () {
    expect(
        macSleepOf(laptop.replaceFirst('sleep                0',
            'sleep                1 (sleep prevented by sharingd, coreaudiod)')),
        (sleeps: true, laptop: true));
  });
  test('a desktop Mac', () {
    const mini = 'AC Power:\n displaysleep 10\n disksleep 10\n sleep ';
    expect(macSleepOf('${mini}1\n'), (sleeps: true, laptop: false));
    expect(macSleepOf('${mini}0\n'), (sleeps: false, laptop: false));
  });
  test('words it does not know name no fault', () {
    for (final t in ['', 'sleep 10', 'pmset: no such thing', 'AC Power:\n sleep soon']) {
      expect(macSleepOf(t).sleeps, isFalse, reason: t);
    }
  });
}
