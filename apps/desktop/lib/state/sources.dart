import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_sources/moe_sources.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'game_library.dart';
import 'settings.dart';

/// Every mod source the app knows, GameBanana first.
final modSourcesProvider = Provider<List<ModSource>>((ref) {
  final sources = <ModSource>[
    GameBananaSource(userAgent: 'MoeModManager/0.1 (desktop)'),
  ];
  ref.onDispose(() {
    for (final s in sources) {
      s.close();
    }
  });
  return sources;
});

ModSource? sourceById(List<ModSource> sources, String id) =>
    sources.where((s) => s.id == id).firstOrNull;

/// Downloads waiting for the installer, deleted after each install and on
/// start.
final downloadsDirProvider = FutureProvider<Directory>((ref) async {
  final app = await ref.watch(appDataDirProvider.future);
  final dir = Directory(p.join(app.path, 'downloads'));
  if (await dir.exists()) {
    try {
      await dir.delete(recursive: true);
    } on FileSystemException {
      // A file still open from a crashed run; harmless.
    }
  }
  await dir.create(recursive: true);
  return dir;
});

/// One download at a time from mod sources, whoever asks: the PC's
/// download queue and installs sent from the phone take turns, in the
/// order they asked, to keep the load on the sites low.
final downloadSlotProvider = Provider<DownloadSlot>((_) => DownloadSlot());

final class DownloadSlot {
  Future<void> _last = Future.value();

  /// Runs [download] once every download asked for before it is over.
  Future<T> run<T>(Future<T> Function() download) {
    final result = _last.then((_) => download());
    _last = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Opens [url] in the default browser.
Future<bool> openInBrowser(Uri url) =>
    launchUrl(url, mode: LaunchMode.externalApplication);

/// Reads a link the user pasted: a page of any source that has the game.
/// Null if no source knows it.
SourceLink? linkFromUrl(List<ModSource> sources, String gameId, String url) {
  for (final s in sources) {
    if (!s.supportsGame(gameId)) continue;
    final item = s.itemIdFromUrl(url);
    if (item != null) return SourceLink(sourceId: s.id, itemId: item);
  }
  return null;
}

/// Fills in [link]'s date from its source, so later update checks have a
/// baseline. Keeps [link] as is if the source cannot say.
Future<SourceLink> withBaseline(
  List<ModSource> sources,
  SourceLink link,
) async {
  if (link.updatedAt != null) return link;
  final source = sources.where((s) => s.id == link.sourceId).firstOrNull;
  if (source == null) return link;
  try {
    final r = await source.releases([link.itemId]);
    final at = r[link.itemId]?.updatedAt;
    return at == null ? link : link.withUpdatedAt(at);
  } on SourceException {
    return link;
  }
}

final class ModUpdatesState {
  const ModUpdatesState({
    this.updates = const {},
    this.checking = false,
    this.checkedAt,
    this.error,
  });

  /// Mod id to its update.
  final Map<String, ModUpdate> updates;
  final bool checking;
  final DateTime? checkedAt;
  final String? error;
}

final modUpdatesProvider =
    NotifierProvider.family<ModUpdatesController, ModUpdatesState, String>(
      ModUpdatesController.new,
    );

/// Update checks for one game's linked mods: once after the first scan,
/// then when the user asks.
class ModUpdatesController extends Notifier<ModUpdatesState> {
  ModUpdatesController(this.gameId);

  final String gameId;
  bool _autoChecked = false;

  @override
  ModUpdatesState build() {
    ref.listen(gameLibraryProvider(gameId), (prev, next) {
      if (!_autoChecked && next.scannedAt != null && !next.scanning) {
        _autoChecked = true;
        unawaited(check());
      }
      // Drop updates for mods that are gone or were updated since.
      if (state.updates.isNotEmpty) {
        final byId = {for (final m in next.mods) m.id: m};
        final kept = {
          for (final e in state.updates.entries)
            if (byId[e.key]?.source case final link?
                when link.itemId == e.value.link.itemId &&
                    isNewer(e.value.release, link))
              e.key: e.value,
        };
        if (kept.length != state.updates.length) {
          state = ModUpdatesState(
            updates: kept,
            checkedAt: state.checkedAt,
            error: state.error,
          );
        }
      }
    });
    // Already scanned before this provider existed: check once, after
    // build (state cannot be read inside it).
    final lib = ref.read(gameLibraryProvider(gameId));
    if (lib.scannedAt != null && !lib.scanning) {
      _autoChecked = true;
      Future.microtask(() {
        if (ref.mounted) unawaited(check());
      });
    }
    return const ModUpdatesState();
  }

  Future<void> check() async {
    if (state.checking) return;
    final mods = ref.read(gameLibraryProvider(gameId)).mods;
    final linked = {for (final m in mods) m.id: ?m.source};
    if (linked.isEmpty) {
      state = ModUpdatesState(checkedAt: DateTime.now());
      return;
    }
    state = ModUpdatesState(
      updates: state.updates,
      checking: true,
      checkedAt: state.checkedAt,
    );
    final result = await checkUpdates(linked, ref.read(modSourcesProvider));
    if (!ref.mounted) return;
    state = ModUpdatesState(
      updates: {for (final u in result.updates) u.modId: u},
      checkedAt: DateTime.now(),
      error: result.errors.isEmpty ? null : result.errors.values.join('; '),
    );
  }
}
