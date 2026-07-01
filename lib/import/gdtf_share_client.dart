import 'dart:typed_data';

/// A fixture entry from the GDTF Share catalog.
class GdtfShareEntry {
  /// Revision ID — use this for download.
  final int rid;

  /// Fixture name (e.g., "MAC Viper Performance").
  final String fixture;

  /// Manufacturer name (e.g., "Martin").
  final String manufacturer;

  /// Revision string.
  final String revision;

  /// File size in bytes.
  final int filesize;

  /// Community rating (0-5).
  final double rating;

  /// GDTF specification version used.
  final String version;

  /// Who uploaded: "Manuf." for manufacturer-uploaded (higher quality).
  final String uploader;

  /// Original uploader's username.
  final String creator;

  /// Unique fixture identifier.
  final String uuid;

  /// Creation timestamp (Unix epoch seconds).
  final int createdAt;

  /// Last modification timestamp (Unix epoch seconds).
  final int lastModified;

  /// Available DMX modes with channel counts.
  final List<GdtfShareMode> modes;

  const GdtfShareEntry({
    required this.rid,
    required this.fixture,
    required this.manufacturer,
    this.revision = '',
    this.filesize = 0,
    this.rating = 0,
    this.version = '',
    this.uploader = '',
    this.creator = '',
    this.uuid = '',
    this.createdAt = 0,
    this.lastModified = 0,
    this.modes = const [],
  });

  /// Whether this was uploaded by the manufacturer (higher quality, likely
  /// includes gobo images and accurate wheel definitions).
  bool get isManufacturerUploaded =>
      uploader.toLowerCase().contains('manuf');

  factory GdtfShareEntry.fromJson(Map<String, dynamic> json) =>
      GdtfShareEntry(
        rid: json['rid'] as int? ?? 0,
        fixture: json['fixture'] as String? ?? '',
        manufacturer: json['manufacturer'] as String? ?? '',
        revision: json['revision'] as String? ?? '',
        filesize: json['filesize'] as int? ?? 0,
        rating: (json['rating'] as num?)?.toDouble() ?? 0,
        version: json['version'] as String? ?? '',
        uploader: json['uploader'] as String? ?? '',
        creator: json['creator'] as String? ?? '',
        uuid: json['uuid'] as String? ?? '',
        createdAt: json['creationDate'] as int? ?? 0,
        lastModified: json['lastModified'] as int? ?? 0,
        modes: (json['modes'] as List?)
                ?.map(
                    (m) => GdtfShareMode.fromJson(m as Map<String, dynamic>))
                .toList() ??
            [],
      );
}

/// A DMX mode available on a GDTF fixture.
class GdtfShareMode {
  final String name;
  final int dmxFootprint;

  const GdtfShareMode({required this.name, this.dmxFootprint = 0});

  factory GdtfShareMode.fromJson(Map<String, dynamic> json) =>
      GdtfShareMode(
        name: json['name'] as String? ?? '',
        dmxFootprint: json['dmxFootprint'] as int? ?? 0,
      );
}

/// Result of a GDTF Share API operation.
class GdtfShareResult<T> {
  final bool success;
  final T? data;
  final String? error;

  const GdtfShareResult.ok(this.data)
      : success = true,
        error = null;
  const GdtfShareResult.fail(this.error)
      : success = false,
        data = null;
}

/// Client for the GDTF Share REST API (https://gdtf-share.com).
///
/// Provides access to the community fixture library including GDTF files
/// with embedded gobo images, wheel definitions, and DMX channel maps.
///
/// ## Authentication
///
/// A free GDTF Share account is required. The API uses session-based
/// authentication with a 2-hour timeout.
///
/// ## API Endpoints
///
/// - **Login:** `POST /apis/public/login.php` — authenticate with credentials
/// - **Get List:** `GET /apis/public/getList.php` — list all fixtures (no server-side filter)
/// - **Download:** `GET /apis/public/downloadFile.php?rid={id}` — download a .gdtf file
///
/// ## Usage
///
/// ```dart
/// final client = GdtfShareClient(httpClient: MyHttpClient());
/// final loginResult = await client.login('user', 'password');
/// if (loginResult.success) {
///   final listResult = await client.getList();
///   final martinFixtures = listResult.data!
///       .where((f) => f.manufacturer == 'Martin')
///       .toList();
///
///   for (final fixture in martinFixtures) {
///     final bytes = await client.downloadFile(fixture.rid);
///     // Parse with GdtfParser, extract images with GdtfImageExtractor
///   }
/// }
/// ```
///
/// ## Note on HTTP Client
///
/// This class defines the API contract but delegates HTTP to an injected
/// [GdtfShareHttpClient] interface. ShowUp provides the concrete implementation
/// using its preferred HTTP library (dart:io HttpClient, package:http, etc.).
/// This keeps the SDK free of HTTP library dependencies.
abstract class GdtfShareClient {
  static const String baseUrl = 'https://gdtf-share.com/apis/public';
  static const String loginEndpoint = '$baseUrl/login.php';
  static const String listEndpoint = '$baseUrl/getList.php';
  static const String downloadEndpoint = '$baseUrl/downloadFile.php';

  /// Whether the client is currently authenticated.
  bool get isAuthenticated;

  /// Authenticate with GDTF Share.
  ///
  /// Returns a session token/cookie that's valid for ~2 hours.
  /// The client stores the session internally for subsequent calls.
  Future<GdtfShareResult<String>> login(String username, String password);

  /// Fetch the complete fixture catalog.
  ///
  /// Returns ALL fixtures on GDTF Share (7000+). There is no server-side
  /// filtering — use [filterByManufacturer] or [filterByName] on the result.
  ///
  /// Requires authentication. Returns error if not logged in.
  Future<GdtfShareResult<List<GdtfShareEntry>>> getList();

  /// Download a GDTF file by revision ID.
  ///
  /// Returns the raw bytes of the .gdtf ZIP archive.
  /// Parse with [GdtfParser] and extract images with [GdtfImageExtractor].
  ///
  /// Requires authentication. Returns error if not logged in.
  Future<GdtfShareResult<Uint8List>> downloadFile(int revisionId);

  // ── Client-side filtering helpers ──

  /// Filter a fixture list by manufacturer name (case-insensitive).
  static List<GdtfShareEntry> filterByManufacturer(
    List<GdtfShareEntry> entries,
    String manufacturer,
  ) {
    final lower = manufacturer.toLowerCase();
    return entries
        .where((e) => e.manufacturer.toLowerCase().contains(lower))
        .toList();
  }

  /// Filter a fixture list by fixture name (case-insensitive).
  static List<GdtfShareEntry> filterByName(
    List<GdtfShareEntry> entries,
    String name,
  ) {
    final lower = name.toLowerCase();
    return entries
        .where((e) => e.fixture.toLowerCase().contains(lower))
        .toList();
  }

  /// Filter to manufacturer-uploaded entries only (higher quality,
  /// more likely to have gobo images).
  static List<GdtfShareEntry> filterManufacturerUploaded(
    List<GdtfShareEntry> entries,
  ) {
    return entries.where((e) => e.isManufacturerUploaded).toList();
  }

  /// Target manufacturers known to have quality GDTF files with gobo images.
  /// Based on the GDTF gobo audit (docs/specs/gdtf-gobo-audit.md).
  static const List<String> priorityManufacturers = [
    'Robe',
    'Martin',
    'Clay Paky',
    'Chauvet',
    'Chauvet Professional',
    'ADJ',
    'American DJ',
    'Elation',
    'ETC',
    'Ayrton',
    'GLP',
    'JB-Lighting',
    'Vari-Lite',
    'Robert Juliat',
    'Showtec',
    'Eurolite',
  ];
}
