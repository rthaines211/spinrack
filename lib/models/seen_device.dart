/// A device that has signed in to an LCS server (`GET /devices/seen`).
class SeenDevice {
  final String id, name, userAgent;
  final DateTime lastSeen;
  const SeenDevice(
      {required this.id,
      required this.name,
      required this.lastSeen,
      this.userAgent = ''});

  factory SeenDevice.fromJson(Map<String, dynamic> j) => SeenDevice(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        userAgent: j['user_agent'] as String? ?? '',
        lastSeen: DateTime.parse(j['last_seen'] as String).toLocal(),
      );

  /// Whether it said what it is. Older SpinRacks don't, and the server
  /// then puts its user agent ("Dart/3.11 (dart:io)") in [name].
  bool get named => name.isNotEmpty && name != userAgent;
  String get shownName => named ? name : 'SpinRack';

  /// Whether it's a SpinRack: not a browser or another reader app, which send
  /// no id (the server makes one up, `ua:…`), nor Claude.
  bool get isSpinRack =>
      id.isNotEmpty &&
      !id.startsWith('ua:') &&
      id != 'claude-lcs' &&
      (named || userAgent.startsWith('Dart/'));
}
