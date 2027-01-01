/// What macOS's `pmset -g custom` says about going to sleep on power.
///
/// [sleeps]: this Mac goes to sleep by itself while plugged in, and then no
/// device reaches it. [laptop]: it has a battery, so the setting is somewhere
/// else. Words it doesn't know mean that it doesn't sleep: a fault that isn't
/// there must never be named.
typedef MacSleep = ({bool sleeps, bool laptop});

MacSleep macSleepOf(String report) {
  var onPower = false, sleeps = false, laptop = false;
  for (final line in report.split('\n')) {
    final heading = RegExp(r'^\s*(\w[\w ]*):\s*$').firstMatch(line)?.group(1);
    if (heading != null) {
      onPower = heading == 'AC Power';
      if (heading == 'Battery Power') laptop = true;
      continue;
    }
    // "sleep 1 (sleep prevented by coreaudiod)". Not disksleep or displaysleep.
    final minutes = RegExp(r'^\s*sleep\s+(\d+)').firstMatch(line)?.group(1);
    if (onPower && minutes != null) sleeps = int.parse(minutes) > 0;
  }
  return (sleeps: sleeps, laptop: laptop);
}
