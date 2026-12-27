import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';
import 'package:moe_library/moe_library.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_ui/moe_ui.dart';

import '../state/attention.dart';
import '../state/downloads.dart';
import '../state/game_library.dart';
import '../state/phone_commands.dart';
import '../state/previews.dart';
import '../state/remote_installs.dart';
import '../state/shell.dart';
import '../state/sources.dart';
import 'browse_page.dart';
import 'downloads_bar.dart';
import 'mod_dialogs.dart';
import 'mod_picture.dart';
import 'page_frame.dart';

/// Conflicts, waiting installs, updates and duplicates of one game, each
/// with what can be done about it.
class AttentionPage extends ConsumerWidget {
  const AttentionPage({super.key, required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(attentionProvider(game.id));
    final lib = ref.watch(gameLibraryProvider(game.id));
    final previews = ref.watch(
      previewsProvider(game.id).select((s) => s.byMod),
    );
    final byId = {for (final m in lib.mods) m.id: m};
    final theme = Theme.of(context);
    final c = MoeColors.of(context);

    Widget? picture(Attention item) {
      final mod = byId[item.mod?.id];
      return mod == null
          ? null
          : modPicture(mod, previews[mod.id]?.basePath, width: 220);
    }

    return Material(
      type: MaterialType.transparency,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          PageColumn(
            child: PageHeading(
              title: 'Needs attention',
              text:
                  'Conflicts, waiting installs, updates and duplicates. Your '
                  'phone shows the same list.',
              back: PcPage.mods,
              action: _Check(game: game),
            ),
          ),
          if (items.isEmpty)
            PageColumn(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 64),
                child: Column(
                  children: [
                    MoeIcon(MoeIcons.allGood, size: 48, color: c.sub),
                    const SizedBox(height: 12),
                    Text('All good', style: theme.textTheme.titleMedium),
                    Text(
                      'No conflicts, duplicates, updates or waiting installs.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(color: c.sub),
                    ),
                  ],
                ),
              ),
            )
          else
            for (final item in items)
              PageColumn(
                key: ValueKey(item.key),
                child: AttentionCard(
                  item: item,
                  picture: picture(item),
                  actions: _actions(context, ref, item, byId),
                ),
              ),
        ],
      ),
    );
  }

  List<AttentionAction> _actions(
    BuildContext context,
    WidgetRef ref,
    Attention item,
    Map<String, LibraryMod> byId,
  ) {
    final lib = ref.read(gameLibraryProvider(game.id).notifier);
    Future<void> show(Future<ErrorReport?> job) async {
      final error = await job;
      if (error != null && context.mounted) showError(error, context: context);
    }

    Future<void> remove(ModSummary m) async {
      final mod = byId[m.id];
      if (mod == null || !await confirmRemove(context, mod)) return;
      await show(lib.remove(mod));
    }

    VoidCallback? turnOff(ModSummary m) => switch (byId[m.id]) {
      final mod? => () => show(lib.setEnabled(mod, false)),
      null => null,
    };

    switch (item) {
      case ConflictAttention(:final a, :final b):
        return [
          (label: 'Keep ${a.name}', run: turnOff(b)),
          (label: 'Keep ${b.name}', run: turnOff(a)),
          (label: 'Allow both', run: () => lib.allowConflict(a.id, b.id)),
        ];
      case InstallAttention(:final download):
        return [
          (label: 'Install…', run: () => _install(context, ref, download.id)),
          (
            label: 'Discard',
            run: () => discardInstall(
              game.id,
              download.id,
              phone: ref.read(remoteInstallsProvider.notifier),
              own: ref.read(downloadQueueProvider.notifier),
            ),
          ),
        ];
      case UpdateAttention(:final mod):
        final link = byId[mod.id]?.source;
        final source = link == null
            ? null
            : sourceById(ref.read(modSourcesProvider), link.sourceId);
        if (link == null || source == null) return const [];
        return [
          (
            label: 'Update…',
            run: () => showSourceItem(context, ref, game, source, link.itemId),
          ),
          (
            label: 'Open mod page',
            run: () => openInBrowser(source.pageUrl(link.itemId)),
          ),
        ];
      case DuplicateAttention(:final mods, :final spare):
        return [
          if (spare != null)
            (label: 'Remove the spare copy…', run: () => remove(spare))
          else
            for (final m in mods)
              (label: 'Remove ${m.name}…', run: () => remove(m)),
          (
            label: mods.length == 2 ? 'Keep both' : 'Keep all',
            run: () => lib.keepDuplicates([for (final m in mods) m.id]),
          ),
        ];
    }
  }

  Future<void> _install(BuildContext context, WidgetRef ref, String id) async {
    final own = ref
        .read(downloadQueueProvider)
        .where((j) => j.id == id)
        .firstOrNull;
    if (own != null) {
      await installDownload(context, ref, game, own);
      return;
    }
    final phone = ref
        .read(remoteInstallsProvider)
        .where((j) => j.id == id)
        .firstOrNull;
    if (phone != null) await installRemoteJob(context, ref, game, phone);
  }
}

/// Looks for newer versions, and says when that was last done.
class _Check extends ConsumerWidget {
  const _Check({required this.game});

  final GameDefinition game;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final upd = ref.watch(modUpdatesProvider(game.id));
    final linked = ref.watch(
      gameLibraryProvider(game.id)
          .select((s) => s.mods.where((m) => m.source != null).length),
    );
    final c = MoeColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall?.copyWith(color: c.sub);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          OutlinedButton.icon(
            onPressed: upd.checking || linked == 0
                ? null
                : ref.read(modUpdatesProvider(game.id).notifier).check,
            icon: upd.checking
                ? const SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const MoeIcon(MoeIcons.reload, size: 18),
            label: Text(upd.checking ? 'Checking…' : 'Check for updates'),
          ),
          const SizedBox(height: 4),
          Text(
            linked == 0
                ? 'Mods you link to their page can be checked for updates.'
                : [
                    '$linked linked to a mod page',
                    if (upd.checkedAt case final at?)
                      'checked ${TimeOfDay.fromDateTime(at).format(context)}',
                  ].join(', '),
            textAlign: TextAlign.end,
            style: small,
          ),
          if (upd.error case final e?)
            Text(
              e,
              textAlign: TextAlign.end,
              style: small?.copyWith(color: c.error),
            ),
        ],
      ),
    );
  }
}
