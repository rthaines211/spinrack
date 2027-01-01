/// What a device read last (`GET /now`). Never a comic in private reading.
typedef DeviceRead = ({DateTime at, String title, bool reading});

/// A device that has signed in to an LCS server (`GET /devices/seen`).
class SeenDevice {
  final String id, name, userAgent;
  final DateTime lastSeen;

  /// Null when it hasn't read, or when nobody asked.
  final DeviceRead? read;

  /// Names its own key, for a device that scanned a code with one. Null for
  /// one that signs in with the password.
  final String? keyId;

  /// The collection it was lent, for a visitor's device with a guest code.
  final String? guestOf;
  const SeenDevice(
      {required this.id,
      required this.name,
      required this.lastSeen,
      this.userAgent = '',
      this.keyId,
      this.guestOf,
      this.read});

  factory SeenDevice.fromJson(Map<String, dynamic> j) => SeenDevice(
        id: j['id'] as String? ?? '',
        name: j['name'] as String? ?? '',
        userAgent: j['user_agent'] as String? ?? '',
        lastSeen: DateTime.parse(j['last_seen'] as String).toLocal(),
        keyId: j['key_id'] as String?,
        guestOf: j['guest_of'] as String?,
        read: switch (j['read']) {
          {'at': final String at} && final Map r => (
              at: DateTime.parse(at).toLocal(),
              title: r['title'] as String? ?? '',
              reading: r['reading'] as bool? ?? false
            ),
          _ => null,
        },
      );

  SeenDevice withRead(DeviceRead? read) => SeenDevice(
      id: id,
      name: name,
      lastSeen: lastSeen,
      userAgent: userAgent,
      keyId: keyId,
      guestOf: guestOf,
      read: read);

  /// Whether it said what it is. Older SpinRacks don't, and the server
  /// then puts its user agent ("Dart/3.11 (dart:io)") in [name].
  bool get named => name.isNotEmpty && name != userAgent;
  String get shownName => named ? name : 'SpinRack';

  /// Whether it's a SpinRack: not a browser or another reader app, which send
  /// no id (the server makes one up, `ua:…`), nor Claude.
  bool get isSpinRack =>
      keyId != null ||
      id.isNotEmpty &&
      !id.startsWith('ua:') &&
      id != 'claude-lcs' &&
      (named || userAgent.startsWith('Dart/'));
}
