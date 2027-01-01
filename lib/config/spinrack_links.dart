/// Whether LCS offers links and codes that *open SpinRack*: an AirDrop to one's
/// own iPad, and the code on a series' page. Off until the SpinRack in the App
/// Store registers `lcs://` and getspinrack.app has its `/open` page: before
/// that they would open nothing. `--dart-define=SPINRACK_LINKS=true` turns it
/// on to try. Mutable so tests can flip it (only tests assign it).
bool spinRackLinks = const bool.fromEnvironment('SPINRACK_LINKS');

/// The page a series' code opens: SpinRack on that series, or the App Store.
const openInSpinRackUrl = 'https://getspinrack.app/open';

/// What the code on a series' page holds: which LCS ([server], the
/// `server_id` of `/healthz`), which series and its name. No address and no
/// password, so it lets nobody in: SpinRack opens the series on a server it is
/// connected to. All of it is behind the `#`, which a browser never sends, so
/// the website doesn't learn what anyone reads.
String seriesCodeText(
        {required String server, required String id, required String name}) =>
    '$openInSpinRackUrl#${Uri(queryParameters: {
          'server': server,
          'series': id,
          'name': name,
        }).query}';
