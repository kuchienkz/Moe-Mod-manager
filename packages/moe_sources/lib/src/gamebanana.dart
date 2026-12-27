import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'html_text.dart';
import 'mod_source.dart';

/// GameBanana (gamebanana.com), through its public `apiv11`.
///
/// GameBanana publishes no API terms we could find (checked 2026-12-12),
/// so this source is polite on purpose: its own User-Agent, at most one
/// request per [minInterval], answers cached for [cacheFor], no bulk
/// fetching, and every item links back to its page.
final class GameBananaSource implements ModSource {
  GameBananaSource({
    this.userAgent = 'MoeModManager/0.1',
    Uri? api,
    Map<String, int>? gameIds,
    HttpClient? client,
    this.fetch,
    this.minInterval = const Duration(milliseconds: 300),
    this.cacheFor = const Duration(minutes: 5),
    bool Function(Uri url)? trustDownload,
    this.maxDownloadBytes = 4 << 30,
  }) : api = api ?? Uri.parse('https://gamebanana.com/apiv11/'),
       gameIds = gameIds ?? defaultGameIds,
       _given = client,
       _trustDownload = trustDownload ?? isOwnUrl;

  /// Our game ids to GameBanana's (checked against the API 2026-12-12).
  static const defaultGameIds = {'genshin': 8552, 'zzz': 19567};

  static const sourceId = 'gamebanana';

  final String userAgent;
  final Uri api;
  final Map<String, int> gameIds;
  final Duration minInterval;
  final Duration cacheFor;
  final int maxDownloadBytes;
  final HttpClient? _given;

  /// Made on first use, so a browser (no `dart:io` sockets) never makes
  /// one when [fetch] is given.
  late final HttpClient _client = (_given ?? HttpClient())
    ..userAgent = userAgent
    ..connectionTimeout = const Duration(seconds: 15);
  bool _clientMade = false;

  /// Fetches API answers in place of the own HTTP client. The web remote
  /// passes one that goes through the PC (browsers may refuse
  /// GameBanana's answers: CORS). Downloads always use the own client.
  final SourceFetch? fetch;
  final bool Function(Uri url) _trustDownload;

  static const _perPage = 20;
  static const _multiChunk = 50;

  @override
  String get id => sourceId;

  @override
  String get name => 'GameBanana';

  @override
  bool get supportsDirectDownload => true;

  @override
  List<SourceSort> get sorts => SourceSort.values;

  @override
  bool supportsGame(String gameId) => gameIds.containsKey(gameId);

  @override
  Uri pageUrl(String itemId) =>
      Uri.parse('https://gamebanana.com/mods/$itemId');

  static final _pageLink = RegExp(
    r'^(?:https?://)?(?:www\.)?gamebanana\.com/(?:mods|dl)/(\d+)(?:[/?#].*)?$',
    caseSensitive: false,
  );

  @override
  String? itemIdFromUrl(String url) {
    final m = _pageLink.firstMatch(url.trim());
    // `/dl/<id>` links name a file, not the item.
    if (m == null || url.toLowerCase().contains('/dl/')) return null;
    return m[1];
  }

  // --- Browse -----------------------------------------------------------

  @override
  Future<SourcePage> browse(
    String gameId, {
    String query = '',
    SourceSort sort = SourceSort.popular,
    int page = 1,
  }) async {
    final game = gameIds[gameId];
    if (game == null) {
      throw SourceException('GameBanana has no section for $gameId.');
    }
    final text = query.trim();
    final Object? json;
    if (text.isEmpty) {
      json = await _get('Mod/Index', {
        '_nPage': '$page',
        '_nPerpage': '$_perPage',
        '_aFilters[Generic_Game]': '$game',
        '_sSort': switch (sort) {
          SourceSort.relevance || SourceSort.popular => 'Generic_MostLiked',
          SourceSort.newest => 'Generic_Newest',
          SourceSort.updated => 'Generic_LatestUpdated',
        },
      });
    } else {
      if (text.length < 2) {
        throw const SourceException('Type at least 2 letters.');
      }
      json = await _get('Util/Search/Results', {
        '_sModelName': 'Mod',
        '_idGameRow': '$game',
        '_sSearchString': text,
        '_nPage': '$page',
        '_sOrder': switch (sort) {
          SourceSort.relevance => 'best_match',
          SourceSort.popular => 'popularity',
          SourceSort.newest => 'date',
          SourceSort.updated => 'udate',
        },
      });
    }
    if (json is! Map) throw const SourceException('Unexpected answer.');
    final meta = json['_aMetadata'];
    final records = json['_aRecords'];
    final items = [
      if (records is List)
        for (final r in records)
          if (r is Map && r['_sModelName'] == 'Mod') ?_summary(r),
    ];
    final total = meta is Map ? _int(meta['_nRecordCount']) : null;
    final complete = meta is Map ? meta['_bIsComplete'] == true : true;
    return SourcePage(
      items: items,
      page: page,
      total: total,
      hasMore: !complete && records is List && records.isNotEmpty,
    );
  }

  SourceItemSummary? _summary(Map r) {
    final id = _int(r['_idRow']);
    final name = r['_sName'];
    if (id == null || name is! String) return null;
    final images = _images(r['_aPreviewMedia']);
    return SourceItemSummary(
      sourceId: sourceId,
      id: '$id',
      name: name.trim(),
      pageUrl: pageUrl('$id'),
      author: _name(r['_aSubmitter']),
      thumbnailUrl: images.isEmpty ? null : images.first.thumb,
      category: _name(r['_aSubCategory']) ?? _name(r['_aRootCategory']),
      likes: _int(r['_nLikeCount']),
      views: _int(r['_nViewCount']),
      updatedAt: _time(r['_tsDateUpdated'] ?? r['_tsDateModified']),
      mature: r['_bHasContentRatings'] == true,
      hasFiles: r['_bHasFiles'] != false,
    );
  }

  // --- Item ---------------------------------------------------------------

  static const _itemProps = [
    '_idRow',
    '_sName',
    '_aSubmitter',
    '_aGame',
    '_aCategory',
    '_aPreviewMedia',
    '_sText',
    '_sVersion',
    '_aFiles',
    '_tsDateAdded',
    '_tsDateUpdated',
    '_nLikeCount',
    '_nViewCount',
    '_nDownloadCount',
    '_bIsNsfw',
  ];

  @override
  Future<SourceItem> item(String itemId) async {
    if (int.tryParse(itemId) == null) {
      throw SourceException('Not a GameBanana mod id: $itemId');
    }
    final r = await _get('Mod/$itemId', {
      '_csvProperties': _itemProps.join(','),
    });
    if (r is! Map || _int(r['_idRow']) == null) {
      throw SourceException('GameBanana mod $itemId not found.');
    }
    final images = _images(r['_aPreviewMedia']);
    final files = newestFirst([
      if (r['_aFiles'] case final List fs)
        for (final f in fs)
          if (f is Map) ?_file(f),
    ]);
    final game = _int((r['_aGame'] as Map?)?['_idRow']);
    final version = r['_sVersion'];
    return SourceItem(
      sourceId: sourceId,
      id: itemId,
      name: (r['_sName'] as String? ?? itemId).trim(),
      pageUrl: pageUrl(itemId),
      author: _name(r['_aSubmitter']),
      thumbnailUrl: images.isEmpty ? null : images.first.thumb,
      category: _name(r['_aCategory']),
      likes: _int(r['_nLikeCount']),
      views: _int(r['_nViewCount']),
      downloads: _int(r['_nDownloadCount']),
      updatedAt: _releaseTime(r),
      mature: r['_bIsNsfw'] == true,
      hasFiles: files.isNotEmpty,
      gameId: game == null
          ? null
          : gameIds.entries.where((e) => e.value == game).firstOrNull?.key,
      images: [for (final i in images) i.full],
      description: r['_sText'] is String
          ? htmlToText(r['_sText'] as String)
          : '',
      version: version is String && version.trim().isNotEmpty
          ? version.trim()
          : null,
      files: files,
    );
  }

  SourceFile? _file(Map f) {
    final id = _int(f['_idRow']);
    final url = f['_sDownloadUrl'];
    if (id == null || url is! String) return null;
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    final md5 = f['_sMd5Checksum'];
    final desc = f['_sDescription'];
    final version = f['_sVersion'];
    return SourceFile(
      id: '$id',
      name: f['_sFile'] as String? ?? '$id',
      downloadUrl: uri,
      size: _int(f['_nFilesize']),
      md5: md5 is String && RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(md5)
          ? md5.toLowerCase()
          : null,
      addedAt: _time(f['_tsDateAdded']),
      description: desc is String && desc.trim().isNotEmpty
          ? desc.trim()
          : null,
      version: version is String && version.trim().isNotEmpty
          ? version.trim()
          : null,
      scanResult: f['_sAvResult'] as String?,
    );
  }

  /// When the item last changed in a way that matters for updates: the
  /// later of its update date and its newest file. Same rule for [item]
  /// and [releases], so the two compare.
  static DateTime? _releaseTime(Map r) {
    final times = <DateTime>[
      ?_time(r['_tsDateUpdated']),
      ?_time(r['_tsDateAdded']),
      if (r['_aFiles'] case final List fs)
        for (final f in fs)
          if (f is Map) ?_time(f['_tsDateAdded']),
    ];
    if (times.isEmpty) return null;
    return times.reduce((a, b) => a.isAfter(b) ? a : b);
  }

  // --- Updates ------------------------------------------------------------

  @override
  Future<Map<String, SourceRelease>> releases(List<String> itemIds) async {
    final ids = {
      for (final i in itemIds)
        if (int.tryParse(i) != null) i,
    }.toList();
    final out = <String, SourceRelease>{};
    for (var i = 0; i < ids.length; i += _multiChunk) {
      final chunk = ids.sublist(
        i,
        i + _multiChunk > ids.length ? ids.length : i + _multiChunk,
      );
      final json = await _get('Mod/Multi', {
        '_csvRowIds': chunk.join(','),
        '_csvProperties':
            '_idRow,_sVersion,_tsDateAdded,_tsDateUpdated,_aFiles',
      });
      if (json is! List) continue;
      for (final r in json) {
        if (r is! Map) continue;
        final id = _int(r['_idRow']);
        if (id == null) continue;
        final v = r['_sVersion'];
        out['$id'] = SourceRelease(
          itemId: '$id',
          updatedAt: _releaseTime(r),
          version: v is String && v.trim().isNotEmpty ? v.trim() : null,
        );
      }
    }
    return out;
  }

  // --- Download -----------------------------------------------------------

  /// An `https` address on gamebanana.com or one of its subdomains: what
  /// downloads may come from, and what the PC fetches for the web remote.
  static bool isOwnUrl(Uri u) =>
      u.scheme == 'https' &&
      (u.host == 'gamebanana.com' || u.host.endsWith('.gamebanana.com'));

  /// Downloads [file]. [baseName] names the saved archive (the installer
  /// falls back to it for the folder name); GameBanana's own file names
  /// are random.
  @override
  Future<File> download(
    SourceFile file,
    Directory into, {
    void Function(int received, int? total)? onProgress,
    CancelToken? cancel,
    String? baseName,
  }) async {
    if (!_trustDownload(file.downloadUrl)) {
      throw SourceException('Refused to download from ${file.downloadUrl}.');
    }
    if ((file.size ?? 0) > maxDownloadBytes) {
      throw const SourceException('That file is too big to be a mod.');
    }
    await into.create(recursive: true);
    var ext = p.extension(file.name).toLowerCase();
    if (!const {'.zip', '.7z', '.rar'}.contains(ext)) ext = '.zip';
    final stem = _safeName(baseName ?? p.basenameWithoutExtension(file.name));
    final target = File(p.join(into.path, '$stem$ext'));
    final part = File('${target.path}.part');

    await _pace();
    final HttpClientResponse res;
    try {
      _clientMade = true;
      final req = await _client.getUrl(file.downloadUrl);
      req.followRedirects = true;
      req.maxRedirects = 5;
      res = await req.close();
    } on IOException catch (e) {
      throw SourceException('Download failed: $e');
    }
    for (final r in res.redirects) {
      if (!_trustDownload(
        r.location.hasScheme
            ? r.location
            : file.downloadUrl.resolveUri(r.location),
      )) {
        await res.drain<void>();
        throw SourceException('Refused redirect to ${r.location}.');
      }
    }
    if (res.statusCode != 200) {
      await res.drain<void>();
      throw SourceException('Download failed: HTTP ${res.statusCode}.');
    }

    final total = res.contentLength >= 0 ? res.contentLength : file.size;
    if ((total ?? 0) > maxDownloadBytes) {
      await res.drain<void>();
      throw const SourceException('That file is too big to be a mod.');
    }
    final digest = _DigestSink();
    final hasher = md5.startChunkedConversion(digest);
    final sink = part.openWrite();
    var got = 0;
    try {
      await for (final chunk in res) {
        if (cancel?.cancelled ?? false) throw const SourceCancelled();
        got += chunk.length;
        if (got > maxDownloadBytes) {
          throw const SourceException('That file is too big to be a mod.');
        }
        sink.add(chunk);
        hasher.add(chunk);
        onProgress?.call(got, total);
      }
      await sink.flush();
      await sink.close();
      hasher.close();
    } on IOException catch (e) {
      await sink.close();
      await _deleteQuietly(part);
      throw SourceException('Download failed: $e');
    } catch (_) {
      await sink.close();
      await _deleteQuietly(part);
      rethrow;
    }
    if (file.md5 case final want? when '${digest.value}' != want) {
      await _deleteQuietly(part);
      throw const SourceException(
        'The download is damaged (checksum differs). Try again.',
      );
    }
    if (await target.exists()) await target.delete();
    return part.rename(target.path);
  }

  static String _safeName(String s) {
    final t = s
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_')
        .replaceAll(RegExp(r'[. ]+$'), '')
        .trim();
    if (t.isEmpty) return 'mod';
    return t.length > 80 ? t.substring(0, 80).trim() : t;
  }

  static Future<void> _deleteQuietly(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      // Left for the next run's cleanup.
    }
  }

  // --- HTTP ---------------------------------------------------------------

  final _cache = <String, ({DateTime at, Object? json})>{};
  Future<void> _gate = Future.value();
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);

  /// Waits until [minInterval] has passed since the last request.
  Future<void> _pace() {
    final run = _gate.then((_) async {
      final wait = _last.add(minInterval).difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      _last = DateTime.now();
    });
    _gate = run;
    return run;
  }

  Future<Object?> _get(String path, Map<String, String> query) async {
    final url = api.resolve(path).replace(queryParameters: query);
    final key = url.toString();
    final hit = _cache[key];
    if (hit != null && DateTime.now().difference(hit.at) < cacheFor) {
      return hit.json;
    }
    await _pace();
    final Object? json;
    try {
      final int status;
      final String body;
      if (fetch case final f?) {
        final res = await f(url).timeout(const Duration(seconds: 30));
        status = res.status;
        body = utf8.decode(res.body, allowMalformed: true);
      } else {
        _clientMade = true;
        final req = await _client.getUrl(url);
        req.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final res = await req.close().timeout(const Duration(seconds: 30));
        status = res.statusCode;
        body = await res.transform(utf8.decoder).join();
      }
      if (status == 429) {
        throw const SourceException(
          'GameBanana asks us to slow down. Try again in a minute.',
        );
      }
      try {
        json = jsonDecode(body);
      } on FormatException {
        throw SourceException('GameBanana: HTTP $status.');
      }
      if (json is Map && json['_sErrorCode'] != null) {
        throw SourceException(
          status == 404
              ? 'Not found on GameBanana.'
              : 'GameBanana: ${json['_sErrorCode']}.',
        );
      }
      if (status != 200) {
        throw SourceException('GameBanana: HTTP $status.');
      }
    } on SourceException {
      rethrow;
    } on TimeoutException {
      throw const SourceException('GameBanana did not answer in time.');
    } catch (e) {
      // Sockets on the PC, or the web remote's link to the PC.
      throw SourceException('Cannot reach GameBanana: $e');
    }
    if (_cache.length > 200) _cache.clear();
    _cache[key] = (at: DateTime.now(), json: json);
    return json;
  }

  @override
  void close() {
    if (_clientMade) _client.close(force: true);
  }

  // --- JSON helpers -------------------------------------------------------

  static int? _int(Object? v) => switch (v) {
    int n => n,
    String s => int.tryParse(s),
    _ => null,
  };

  static DateTime? _time(Object? v) {
    final s = _int(v);
    return s == null || s <= 0
        ? null
        : DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
  }

  static String? _name(Object? v) {
    if (v is! Map) return null;
    final n = v['_sName'];
    return n is String && n.trim().isNotEmpty ? n.trim() : null;
  }

  static List<({Uri thumb, Uri full})> _images(Object? media) {
    if (media is! Map) return const [];
    final list = media['_aImages'];
    if (list is! List) return const [];
    final out = <({Uri thumb, Uri full})>[];
    for (final i in list) {
      if (i is! Map) continue;
      final base = i['_sBaseUrl'];
      final file = i['_sFile'];
      if (base is! String || file is! String) continue;
      Uri at(Object? f) => Uri.parse('$base/${f is String ? f : file}');
      out.add((
        thumb: at(i['_sFile530'] ?? i['_sFile220']),
        full: at(i['_sFile800'] ?? file),
      ));
    }
    return out;
  }
}

final class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
