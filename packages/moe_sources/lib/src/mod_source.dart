import 'dart:io';

/// Fetches [url] with a `GET`; the whole body.
typedef SourceFetch = Future<({int status, List<int> body})> Function(Uri url);

/// A place to find mods: a website or service behind one interface, so
/// browsing, installing and update checks are not tied to one site.
abstract interface class ModSource {
  /// Stable id, stored in sidecars (`source.id`), e.g. `gamebanana`.
  String get id;

  /// Display name.
  String get name;

  /// True if [download] works. Otherwise the app opens [pageUrl] and the
  /// user downloads by hand.
  bool get supportsDirectDownload;

  /// Orders [browse] offers, best first.
  List<SourceSort> get sorts;

  /// Whether this source has mods for the game with this id (`zzz`, …).
  bool supportsGame(String gameId);

  /// One page of mods for a game; [query] narrows by text.
  Future<SourcePage> browse(
    String gameId, {
    String query = '',
    SourceSort sort = SourceSort.popular,
    int page = 1,
  });

  /// Full details of one item. Throws [SourceException].
  Future<SourceItem> item(String itemId);

  /// The current release of each item, for update checks. Items the source
  /// no longer has are left out.
  Future<Map<String, SourceRelease>> releases(List<String> itemIds);

  /// The item's web page.
  Uri pageUrl(String itemId);

  /// The item id in a link to one of this source's pages, or null.
  String? itemIdFromUrl(String url);

  /// Downloads [file] into [into] and returns the archive, named
  /// [baseName] plus the file's extension if given. Throws
  /// [SourceException], or [SourceCancelled] once [cancel] is cancelled.
  Future<File> download(
    SourceFile file,
    Directory into, {
    void Function(int received, int? total)? onProgress,
    CancelToken? cancel,
    String? baseName,
  });

  void close();
}

enum SourceSort {
  /// Best text match; only with a query.
  relevance,
  popular,
  newest,
  updated,
}

/// One page of browse results.
final class SourcePage {
  const SourcePage({
    required this.items,
    required this.page,
    required this.total,
    required this.hasMore,
  });

  final List<SourceItemSummary> items;
  final int page;

  /// Items across all pages, if the source says.
  final int? total;
  final bool hasMore;
}

/// An item as listed in browse results.
class SourceItemSummary {
  const SourceItemSummary({
    required this.sourceId,
    required this.id,
    required this.name,
    required this.pageUrl,
    this.author,
    this.thumbnailUrl,
    this.category,
    this.likes,
    this.views,
    this.updatedAt,
    this.mature = false,
    this.hasFiles = true,
  });

  final String sourceId;
  final String id;
  final String name;
  final Uri pageUrl;
  final String? author;
  final Uri? thumbnailUrl;

  /// Category or character name at the source.
  final String? category;
  final int? likes;
  final int? views;
  final DateTime? updatedAt;

  /// The source marks it as mature content.
  final bool mature;
  final bool hasFiles;
}

/// Full details of one item.
final class SourceItem extends SourceItemSummary {
  const SourceItem({
    required super.sourceId,
    required super.id,
    required super.name,
    required super.pageUrl,
    super.author,
    super.thumbnailUrl,
    super.category,
    super.likes,
    super.views,
    super.updatedAt,
    super.mature,
    super.hasFiles,
    this.gameId,
    this.images = const [],
    this.description = '',
    this.version,
    this.files = const [],
    this.downloads,
  });

  /// Our game id, if the source's game maps to one.
  final String? gameId;

  /// Preview images, largest size offered.
  final List<Uri> images;

  /// Plain text.
  final String description;
  final String? version;

  /// Downloadable files, newest first (see [newestFirst]).
  final List<SourceFile> files;
  final int? downloads;

  SourceRelease get release =>
      SourceRelease(itemId: id, updatedAt: updatedAt, version: version);
}

/// One downloadable file of an item.
final class SourceFile {
  const SourceFile({
    required this.id,
    required this.name,
    required this.downloadUrl,
    this.size,
    this.md5,
    this.addedAt,
    this.description,
    this.version,
    this.scanResult,
  });

  final String id;
  final String name;
  final Uri downloadUrl;
  final int? size;

  /// Lowercase hex MD5, checked after download if given.
  final String? md5;
  final DateTime? addedAt;
  final String? description;

  /// The file's own version, if the source gives one per file.
  final String? version;

  /// The source's virus scan verdict, e.g. `clean`, if it scans.
  final String? scanResult;
}

/// Orders [files] newest first: by date added, then by version, then by
/// id (sources give later files higher ids).
List<SourceFile> newestFirst(Iterable<SourceFile> files) {
  int byId(SourceFile a, SourceFile b) {
    final x = int.tryParse(a.id);
    final y = int.tryParse(b.id);
    if (x != null && y != null) return y.compareTo(x);
    return b.id.compareTo(a.id);
  }

  return files.toList()..sort((a, b) {
    final at = (b.addedAt ?? DateTime(0)).compareTo(a.addedAt ?? DateTime(0));
    if (at != 0) return at;
    final v = compareVersions(b.version, a.version);
    return v != 0 ? v : byId(a, b);
  });
}

/// Compares version strings like `1.2`, `v1.10b` part by part, numbers as
/// numbers. A missing version sorts first.
int compareVersions(String? a, String? b) {
  if (a == b) return 0;
  if (a == null) return -1;
  if (b == null) return 1;
  final part = RegExp(r'\d+|[a-z]+', caseSensitive: false);
  final x = part.allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final y = part.allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final n = int.tryParse(x[i]);
    final m = int.tryParse(y[i]);
    final c = n != null && m != null ? n.compareTo(m) : x[i].compareTo(y[i]);
    if (c != 0) return c;
  }
  return x.length.compareTo(y.length);
}

/// What an item looks like now, for update checks.
final class SourceRelease {
  const SourceRelease({required this.itemId, this.updatedAt, this.version});

  final String itemId;
  final DateTime? updatedAt;
  final String? version;
}

final class SourceException implements Exception {
  const SourceException(this.message);

  final String message;

  @override
  String toString() => message;
}

final class SourceCancelled extends SourceException {
  const SourceCancelled() : super('Cancelled.');
}

/// Cancels a [ModSource.download].
final class CancelToken {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}
