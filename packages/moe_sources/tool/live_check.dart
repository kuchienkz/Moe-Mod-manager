// Read-only check of the GameBanana source against the live site: browse,
// search, one item, releases. With `--download <dir>`, also downloads the
// item's newest file there (checks the MD5).
//
//   dart run packages/moe_sources/tool/live_check.dart [itemId] [--download <dir>]
import 'dart:io';

import 'package:moe_sources/moe_sources.dart';

Future<void> main(List<String> args) async {
  final dl = args.indexOf('--download');
  final dir = dl >= 0 && dl + 1 < args.length ? args[dl + 1] : null;
  final rest = [
    for (var i = 0; i < args.length; i++)
      if (dl < 0 || (i != dl && i != dl + 1)) args[i],
  ];
  final gb = GameBananaSource(userAgent: 'MoeModManager/0.1 (live check)');
  try {
    for (final sort in [SourceSort.popular, SourceSort.updated]) {
      final page = await gb.browse('zzz', sort: sort);
      print(
        'browse $sort: ${page.items.length} of ${page.total}, '
        'more: ${page.hasMore}',
      );
      for (final i in page.items.take(3)) {
        print(
          '  ${i.id} ${i.name} by ${i.author} [${i.category}] '
          '${i.likes} likes, mature: ${i.mature}, ${i.updatedAt}',
        );
      }
    }
    final found = await gb.browse(
      'genshin',
      query: 'furina',
      sort: SourceSort.relevance,
    );
    print('search genshin "furina": ${found.items.length} of ${found.total}');

    final id = rest.isNotEmpty ? rest.first : found.items.first.id;
    final item = await gb.item(id);
    print(
      'item ${item.id}: ${item.name} (${item.gameId}) by ${item.author}, '
      '${item.images.length} images, version ${item.version}, '
      'updated ${item.updatedAt}, mature ${item.mature}',
    );
    print('  ${item.description.split('\n').take(3).join(' / ')}');
    for (final f in item.files) {
      print(
        '  file ${f.id} ${f.name} ${f.size} B, md5 ${f.md5}, '
        '${f.addedAt}, scan ${f.scanResult}: ${f.description ?? ''}',
      );
    }
    final rel = await gb.releases([id, '1']);
    print(
      'releases: ${{for (final e in rel.entries) e.key: e.value.updatedAt}}',
    );
    print('same date as item: ${rel[id]?.updatedAt == item.updatedAt}');

    if (dir != null && item.files.isNotEmpty) {
      final file = await gb.download(
        item.files.first,
        Directory(dir),
        baseName: item.name,
      );
      print('  saved ${file.path} (${await file.length()} B)');
    }
  } finally {
    gb.close();
  }
}
