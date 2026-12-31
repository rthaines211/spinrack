/// How long a scan still takes, from how fast it has gone since it was first
/// seen. The server is asked every few seconds, so it knows more each time.
class ScanTimer {
  DateTime? _since;
  int _first = 0;

  /// "About 5 minutes left", or null while there is nothing to go by.
  String? left({required int scanned, required int total, required DateTime now}) {
    final since = _since;
    // Another scan, or the clock was set back.
    if (since == null || scanned < _first || now.isBefore(since)) {
      _since = now;
      _first = scanned;
      return null;
    }
    final done = scanned - _first;
    final took = now.difference(since);
    // Less than a few seconds says little about the rest.
    if (done < 1 || total <= scanned || took < const Duration(seconds: 3)) {
      return null;
    }
    return timeLeft(took * ((total - scanned) / done));
  }

  /// No scan is going on.
  void reset() => _since = null;
}

String timeLeft(Duration d) {
  if (d < const Duration(minutes: 1)) return 'Less than a minute left';
  final minutes = (d.inSeconds / 60).round();
  if (minutes < 55) {
    return 'About $minutes ${minutes == 1 ? 'minute' : 'minutes'} left';
  }
  final hours = (minutes / 60).round();
  return 'About $hours ${hours == 1 ? 'hour' : 'hours'} left';
}
