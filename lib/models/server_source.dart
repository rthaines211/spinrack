import 'dart:convert';

enum SourceType {
  custom('LCS'),
  opds('OPDS'),
  komga('Komga'),
  kavita('Kavita'),

  /// No server: comics imported from files (`LocalClient`).
  local('On this device'),

  /// No server: a folder in someone's own cloud (`CloudClient`).
  dropbox('Dropbox'),
  oneDrive('OneDrive'),
  googleDrive('Google Drive'),

  /// No server of comics: a shared folder of a Mac, PC or NAS
  /// (`NetworkDrive`). Kept like a cloud in every other way.
  networkDrive('Network drive');

  const SourceType(this.label);

  bool get isCloud =>
      this == dropbox ||
      this == oneDrive ||
      this == googleDrive ||
      this == networkDrive;

  /// A cloud that lets the app open only the files a person picks on its own
  /// page: there are no folders to choose from.
  bool get picksComics => this == googleDrive;

  /// The server software's name, as the Servers list shows it.
  final String label;
}

/// A local source's `baseUrl`. Not empty, because an empty address means
/// "no server set up yet" (onboarding shows, the Servers list hides it).
const localBaseUrl = 'local:';

enum AuthType { none, basic, apiKey }

class ServerSource {
  final String id;
  final String name;
  final SourceType type;
  final String baseUrl;
  final AuthType authType;
  final String? username;
  final String? password;
  final String? apiKey;

  /// OPDS only: the catalog's path (and query) on [baseUrl], which is just
  /// the origin, so cover paths from the feed concatenate onto it and
  /// credentials go to that origin alone. Kept with the secrets: Kavita's
  /// OPDS path carries the account's API key. A cloud keeps its library
  /// folder here (`CloudFolder.encode`), and has nothing else secret: its
  /// token is in `CloudTokenStore`.
  final String? catalogPath;

  /// OPDS only: list the catalog's every PDF and ePUB, not only those it calls
  /// comics.
  final bool allBooks;
  final bool isDefault;

  const ServerSource({
    required this.id,
    required this.name,
    required this.type,
    required this.baseUrl,
    required this.authType,
    this.username,
    this.password,
    this.apiKey,
    this.catalogPath,
    this.allBooks = false,
    this.isDefault = false,
  });

  factory ServerSource.createDefault({required String url}) {
    return ServerSource(
      id: 'default',
      name: 'My Server',
      type: SourceType.custom,
      baseUrl: url,
      authType: AuthType.none,
      isDefault: true,
    );
  }

  /// The "On this device" source. A fresh [id] each time it's added: a
  /// forgotten source's id is never reused.
  const ServerSource.local({required String id, bool isDefault = false})
      : this(
          id: id,
          name: 'On this device',
          type: SourceType.local,
          baseUrl: localBaseUrl,
          authType: AuthType.none,
          isDefault: isDefault,
        );

  /// A folder of a cloud. [account] is whose it is, as they know it.
  ServerSource.cloud(
      {required String id,
      required SourceType type,
      required String account,
      required String folder,
      bool isDefault = false})
      : this(
          id: id,
          name: type.label,
          type: type,
          baseUrl: '${type.name.toLowerCase()}:',
          authType: AuthType.none,
          username: account,
          catalogPath: folder,
          isDefault: isDefault,
        );

  /// The address as the user typed it: the catalog URL for OPDS.
  String get address => '$baseUrl${catalogPath ?? ''}';

  Map<String, String> get authHeaders {
    switch (authType) {
      case AuthType.none:
        return {};
      case AuthType.basic:
        final encoded = base64Encode(
          utf8.encode('${username ?? ''}:${password ?? ''}'),
        );
        return {'Authorization': 'Basic $encoded'};
      case AuthType.apiKey:
        return type == SourceType.komga || type == SourceType.kavita
            ? {'X-API-Key': apiKey ?? ''}
            : {'Authorization': 'Bearer ${apiKey ?? ''}'};
    }
  }

  ServerSource copyWith({
    String? name,
    String? baseUrl,
    AuthType? authType,
    String? username,
    String? password,
    String? apiKey,
    String? catalogPath,
  }) {
    return ServerSource(
      id: id,
      name: name ?? this.name,
      type: type,
      baseUrl: baseUrl ?? this.baseUrl,
      authType: authType ?? this.authType,
      username: username ?? this.username,
      password: password ?? this.password,
      apiKey: apiKey ?? this.apiKey,
      catalogPath: catalogPath ?? this.catalogPath,
      allBooks: allBooks,
      isDefault: isDefault,
    );
  }

  /// Serializes for SharedPreferences (non-sensitive fields only).
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'base_url': baseUrl,
        'auth_type': authType.name,
        if (username != null) 'username': username,
        // password, apiKey and catalogPath stored separately in secure storage
        if (allBooks) 'all_books': true,
        'is_default': isDefault,
      };

  factory ServerSource.fromJson(Map<String, dynamic> json) {
    return ServerSource(
      id: json['id'] as String,
      name: json['name'] as String,
      type: SourceType.values.byName(json['type'] as String),
      baseUrl: json['base_url'] as String,
      authType: AuthType.values.byName(json['auth_type'] as String),
      username: json['username'] as String?,
      password: json['password'] as String?,
      apiKey: json['api_key'] as String?,
      catalogPath: json['catalog_path'] as String?,
      allBooks: json['all_books'] as bool? ?? false,
      isDefault: json['is_default'] as bool? ?? false,
    );
  }
}
