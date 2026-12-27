import 'dart:io';

import 'package:moe_sources/moe_sources.dart';

import 'demo_library.dart';

/// The made-up mod site of the demo ([DemoLibrary.catalog]). Nothing goes
/// to the internet; installs are pretended by the demo PC.
final class DemoSource implements ModSource {
  @override
  String get id => DemoLibrary.sourceId;

  @override
  String get name => 'Demo mods';

  @override
  bool get supportsDirectDownload => true;

  @override
  List<SourceSort> get sorts => const [
    SourceSort.relevance,
    SourceSort.popular,
    SourceSort.newest,
  ];

  @override
  bool supportsGame(String gameId) => gameId == DemoLibrary.gameId;

  static const pageSize = 8;

  @override
  Future<SourcePage> browse(
    String gameId, {
    String query = '',
    SourceSort sort = SourceSort.popular,
    int page = 1,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final q = query.trim().toLowerCase();
    final all = [
      for (final i in DemoLibrary.catalog)
        if (q.isEmpty ||
            i.name.toLowerCase().contains(q) ||
            (i.author ?? '').toLowerCase().contains(q))
          i,
    ];
    if (sort == SourceSort.newest || sort == SourceSort.updated) {
      all.sort((a, b) => b.updatedAt!.compareTo(a.updatedAt!));
    } else {
      all.sort((a, b) => b.likes!.compareTo(a.likes!));
    }
    final start = (page - 1) * pageSize;
    return SourcePage(
      items: all.skip(start).take(pageSize).toList(),
      page: page,
      total: all.length,
      hasMore: start + pageSize < all.length,
    );
  }

  @override
  Future<SourceItem> item(String itemId) async =>
      DemoLibrary.itemById(itemId) ??
      (throw const SourceException('This demo has no such mod.'));

  @override
  Future<Map<String, SourceRelease>> releases(List<String> itemIds) async => {
    for (final id in itemIds)
      if (DemoLibrary.itemById(id) case final i?) id: i.release,
  };

  @override
  Uri pageUrl(String itemId) => Uri(scheme: 'demo', path: 'mod/$itemId');

  @override
  String? itemIdFromUrl(String url) {
    final m = RegExp(r'^demo:mod/(\d+)$').firstMatch(url.trim());
    return m?[1];
  }

  @override
  Future<File> download(
    SourceFile file,
    Directory into, {
    void Function(int received, int? total)? onProgress,
    CancelToken? cancel,
    String? baseName,
  }) => throw const SourceException('The demo downloads nothing.');

  @override
  void close() {}
}
