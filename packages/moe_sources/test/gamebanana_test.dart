import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

/// A stand-in for gamebanana.com: answers apiv11 paths from [routes] and
/// serves `/dl/<id>` with a redirect to `/files/<id>`.
final class _FakeBanana {
  late final HttpServer server;
  final requests = <Uri>[];
  final routes = <String, Object? Function(Uri)>{};
  final files = <String, List<int>>{};

  Uri get base => Uri.parse('http://127.0.0.1:${server.port}/');

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      requests.add(req.uri);
      final path = req.uri.path;
      final res = req.response;
      if (path.startsWith('/dl/')) {
        res.redirect(base.resolve('/files/${path.substring(4)}'));
        return;
      }
      if (path.startsWith('/files/')) {
        final body = files[path.substring(7)];
        if (body == null) {
          res.statusCode = 404;
        } else {
          res.contentLength = body.length;
          res.add(body);
        }
        await res.close();
        return;
      }
      final route = routes[path.replaceFirst('/apiv11/', '')];
      if (route == null) {
        res.statusCode = 404;
        res.write('{"_sErrorCode":"NOT_FOUND"}');
      } else {
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode(route(req.uri)));
      }
      await res.close();
    });
  }
}

Map<String, Object?> _record(int id, String name, {int likes = 1}) => {
  '_idRow': id,
  '_sModelName': 'Mod',
  '_sName': name,
  '_tsDateModified': 1720000000,
  '_bHasFiles': true,
  '_bHasContentRatings': id.isOdd,
  '_nLikeCount': likes,
  '_aSubmitter': {'_sName': 'someone'},
  '_aRootCategory': {'_sName': 'Character Skins'},
  '_aSubCategory': {'_sName': 'Ellen Joe'},
  '_aPreviewMedia': {
    '_aImages': [
      {
        '_sBaseUrl': 'https://images.gamebanana.com/img/ss/mods',
        '_sFile': 'a.jpg',
        '_sFile530': '530-90_a.jpg',
      },
    ],
  },
};

void main() {
  late _FakeBanana fake;
  late GameBananaSource gb;
  late Directory tmp;

  setUp(() async {
    fake = _FakeBanana();
    await fake.start();
    tmp = await Directory.systemTemp.createTemp('moe_sources_test_');
    gb = GameBananaSource(
      api: fake.base.resolve('/apiv11/'),
      minInterval: Duration.zero,
      trustDownload: (u) => u.host == '127.0.0.1',
    );
  });

  tearDown(() async {
    gb.close();
    await fake.server.close(force: true);
    await tmp.delete(recursive: true);
  });

  test('browse without a query lists the game, sorted', () async {
    fake.routes['Mod/Index'] = (uri) => {
      '_aMetadata': {'_nRecordCount': 2, '_bIsComplete': true},
      '_aRecords': [_record(1, 'Ellen Maid', likes: 9), _record(2, 'Corin')],
    };
    final page = await gb.browse('zzz', sort: SourceSort.newest);
    final q = fake.requests.single.queryParameters;
    expect(q['_aFilters[Generic_Game]'], '19567');
    expect(q['_sSort'], 'Generic_Newest');
    expect(page.items.map((i) => i.name), ['Ellen Maid', 'Corin']);
    expect(page.hasMore, isFalse);
    final first = page.items.first;
    expect(first.id, '1');
    expect(first.author, 'someone');
    expect(first.category, 'Ellen Joe');
    expect(first.likes, 9);
    expect(first.mature, isTrue);
    expect(first.thumbnailUrl.toString(), endsWith('/530-90_a.jpg'));
    expect(first.pageUrl.toString(), 'https://gamebanana.com/mods/1');
  });

  test('browse with a query searches; answers are cached', () async {
    fake.routes['Util/Search/Results'] = (uri) => {
      '_aMetadata': {'_nRecordCount': 30, '_bIsComplete': false},
      '_aRecords': [
        _record(3, 'Furina'),
        {'_idRow': 4, '_sModelName': 'Wip', '_sName': 'not a mod'},
      ],
    };
    final page = await gb.browse('genshin', query: ' furina ', page: 2);
    final q = fake.requests.single.queryParameters;
    expect(q['_idGameRow'], '8552');
    expect(q['_sSearchString'], 'furina');
    expect(q['_nPage'], '2');
    expect(q['_sOrder'], 'popularity');
    expect(page.items.single.name, 'Furina');
    expect(page.hasMore, isTrue);

    await gb.browse('genshin', query: 'furina', page: 2);
    expect(fake.requests, hasLength(1));
  });

  test(
    'fetch: answers come through it, errors become SourceException',
    () async {
      final asked = <Uri>[];
      var fail = false;
      final viaPc = GameBananaSource(
        minInterval: Duration.zero,
        fetch: (url) async {
          asked.add(url);
          if (fail) throw StateError('PC offline');
          return (
            status: 200,
            body: utf8.encode(
              jsonEncode({
                '_aMetadata': {'_nRecordCount': 1, '_bIsComplete': true},
                '_aRecords': [_record(5, 'Via PC')],
              }),
            ),
          );
        },
      );
      addTearDown(viaPc.close);
      final page = await viaPc.browse('zzz');
      expect(page.items.single.name, 'Via PC');
      expect(asked.single.host, 'gamebanana.com');
      expect(GameBananaSource.isOwnUrl(asked.single), isTrue);
      fail = true;
      await expectLater(
        viaPc.browse('zzz', sort: SourceSort.newest),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('unknown game and short queries fail clearly', () async {
    await expectLater(gb.browse('starrail'), throwsA(isA<SourceException>()));
    await expectLater(
      gb.browse('zzz', query: 'a'),
      throwsA(isA<SourceException>()),
    );
  });

  test('item: files newest first, text from HTML, release date', () async {
    fake.routes['Mod/42'] = (uri) => {
      '_idRow': 42,
      '_sName': ' Ellen Bunny ',
      '_aSubmitter': {'_sName': 'maker'},
      '_aGame': {'_idRow': 19567},
      '_aCategory': {'_sName': 'Ellen Joe'},
      '_sText': '<p>Hello &amp; welcome</p><ul><li>one</li><li>two</li></ul>',
      '_sVersion': '1.2',
      '_tsDateAdded': 1700000000,
      '_tsDateUpdated': 1710000000,
      '_bIsNsfw': false,
      '_aFiles': [
        {
          '_idRow': 7,
          '_sFile': 'old.zip',
          '_sDownloadUrl': 'https://gamebanana.com/dl/7',
          '_tsDateAdded': 1700000000,
        },
        {
          '_idRow': 8,
          '_sFile': 'new.7z',
          '_nFilesize': 10,
          '_sMd5Checksum': 'ABCDEFABCDEFABCDEFABCDEFABCDEFAB',
          '_sDownloadUrl': 'https://gamebanana.com/dl/8',
          '_tsDateAdded': 1720000000,
          '_sAvResult': 'clean',
          '_sVersion': ' 1.2 ',
          '_sDescription': 'Bunny outfit',
        },
      ],
    };
    final item = await gb.item('42');
    expect(item.name, 'Ellen Bunny');
    expect(item.gameId, 'zzz');
    expect(item.description, 'Hello & welcome\n\n• one\n• two');
    expect(item.version, '1.2');
    expect(item.files.map((f) => f.id), ['8', '7']);
    expect(item.files.first.md5, 'abcdefabcdefabcdefabcdefabcdefab');
    expect(item.files.first.scanResult, 'clean');
    expect(item.files.first.version, '1.2');
    expect(item.files.first.description, 'Bunny outfit');
    expect(item.files.last.version, isNull);
    // The newest file is later than the update date.
    expect(
      item.updatedAt,
      DateTime.fromMillisecondsSinceEpoch(1720000000 * 1000, isUtc: true),
    );
    await expectLater(gb.item('nope'), throwsA(isA<SourceException>()));
    await expectLater(gb.item('43'), throwsA(isA<SourceException>()));
  });

  test('releases and update checks', () async {
    fake.routes['Mod/Multi'] = (uri) => [
      {
        '_idRow': 42,
        '_tsDateAdded': 1700000000,
        '_tsDateUpdated': 1710000000,
        '_aFiles': [
          {'_tsDateAdded': 1720000000},
        ],
      },
      {'_idRow': 43, '_tsDateAdded': 1700000000},
    ];
    final r = await gb.releases(['42', '43', '44', 'x']);
    expect(fake.requests.single.queryParameters['_csvRowIds'], '42,43,44');
    expect(r.keys, unorderedEquals(['42', '43']));

    DateTime at(int s) =>
        DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);
    final result = await checkUpdates(
      {
        'modA': SourceLink(
          sourceId: 'gamebanana',
          itemId: '42',
          updatedAt: at(1710000000),
        ),
        'modB': SourceLink(
          sourceId: 'gamebanana',
          itemId: '43',
          updatedAt: at(1700000000),
        ),
        'modC': const SourceLink(sourceId: 'gamebanana', itemId: '42'),
        'modD': const SourceLink(sourceId: 'elsewhere', itemId: '1'),
      },
      [gb],
    );
    expect(result.updates.map((u) => u.modId), ['modA']);
    expect(result.errors, isEmpty);
  });

  test('download follows the redirect and checks the MD5', () async {
    final bytes = utf8.encode('PK fake archive');
    fake.files['8'] = bytes;
    final file = SourceFile(
      id: '8',
      name: 'abc123.7z',
      downloadUrl: fake.base.resolve('/dl/8'),
      md5: md5.convert(bytes).toString(),
    );
    var last = 0;
    final saved = await gb.download(
      file,
      tmp,
      baseName: 'Ellen: Bunny?',
      onProgress: (got, _) => last = got,
    );
    expect(p.basename(saved.path), 'Ellen_ Bunny_.7z');
    expect(await saved.readAsBytes(), bytes);
    expect(last, bytes.length);

    final bad = SourceFile(
      id: '8',
      name: 'x.zip',
      downloadUrl: fake.base.resolve('/dl/8'),
      md5: '0' * 32,
    );
    await expectLater(
      gb.download(bad, tmp, baseName: 'bad'),
      throwsA(isA<SourceException>()),
    );
    expect(File(p.join(tmp.path, 'bad.zip.part')).existsSync(), isFalse);

    final cancel = CancelToken()..cancel();
    await expectLater(
      gb.download(file, tmp, baseName: 'c', cancel: cancel),
      throwsA(isA<SourceCancelled>()),
    );
  });

  test('download refuses untrusted hosts', () async {
    final real = GameBananaSource();
    addTearDown(real.close);
    await expectLater(
      real.download(
        SourceFile(
          id: '1',
          name: 'a.zip',
          downloadUrl: Uri.parse('http://evil.example/a.zip'),
        ),
        tmp,
      ),
      throwsA(isA<SourceException>()),
    );
  });

  test('itemIdFromUrl reads mod page links only', () {
    expect(gb.itemIdFromUrl('https://gamebanana.com/mods/527697'), '527697');
    expect(gb.itemIdFromUrl('gamebanana.com/mods/12/updates'), '12');
    expect(gb.itemIdFromUrl('https://www.gamebanana.com/mods/5?x=1'), '5');
    expect(gb.itemIdFromUrl('https://gamebanana.com/dl/1235433'), isNull);
    expect(gb.itemIdFromUrl('https://example.com/mods/1'), isNull);
    expect(gb.itemIdFromUrl('hello'), isNull);
  });

  test('htmlToText decodes entities and keeps paragraphs', () {
    expect(
      htmlToText('a<br>b&#39;s &lt;x&gt;<script>bad()</script><div>c</div>'),
      "a\nb's <x>\nc",
    );
  });

  test('newest first: date, then version, then id', () {
    SourceFile f(String id, {int? at, String? v}) => SourceFile(
      id: id,
      name: '$id.zip',
      downloadUrl: Uri.parse('https://gamebanana.com/dl/$id'),
      addedAt: at == null ? null : DateTime.utc(2026, 1, at),
      version: v,
    );
    final sorted = newestFirst([
      f('1', at: 1, v: '1.9'),
      f('2', at: 1, v: '1.10'),
      f('5'),
      f('3', at: 2),
      f('4', at: 2),
    ]);
    expect(sorted.map((x) => x.id), ['4', '3', '2', '1', '5']);
    expect(compareVersions('v2', '1.9'), greaterThan(0));
    expect(compareVersions(null, '1'), lessThan(0));
  });
}
