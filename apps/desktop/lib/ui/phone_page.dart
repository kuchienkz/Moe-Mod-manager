import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moe_protocol/moe_protocol.dart';
import 'package:moe_sync/moe_sync.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../state/errors.dart';
import '../state/game_bridge.dart';
import '../state/settings.dart';
import '../state/shell.dart';
import '../state/sync.dart';
import 'page_frame.dart';

/// Pair phones, see who is connected, revoke access.
class PhonePage extends ConsumerWidget {
  const PhonePage({super.key});

  static Widget _page(List<Widget> children) => Material(
    type: MaterialType.transparency,
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 32),
      child: PageColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(syncChangesProvider);
    final server = ref.watch(syncServerProvider);
    final theme = Theme.of(context);

    return switch (server) {
      AsyncData(value: null) => _page([
        const PageHeading(
          title: 'Phone and browsers',
          text: 'Control your mods from another device on the same network.',
          back: PcPage.settings,
        ),
        Text(
          'The phone server is off: phones cannot reach this PC.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        const _ServerControls(running: false),
      ]),
      AsyncData(value: final server?) => _page([
        const PageHeading(
          title: 'Phone and browsers',
          text: 'Control your mods from another device on the same network.',
          back: PcPage.settings,
        ),
        FutureBuilder(
          future: SyncServer.lanAddresses(),
          builder: (context, snap) => Text(
            server.boundPort == null
                ? 'Server stopped.'
                : 'Listening on port ${server.boundPort}'
                      '${snap.hasData ? ' · ${snap.data!.join(', ')}' : ''}',
            style: theme.textTheme.bodySmall,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'If Windows asks, allow Moe Mod Manager on private networks, or '
          'the phone cannot reach it.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        const _ServerControls(running: true),
        const SizedBox(height: 16),
        _Pairing(server: server),
        const SizedBox(height: 24),
        _WebRemote(server: server),
        const SizedBox(height: 24),
        const _ReloadSettings(),
        const SizedBox(height: 32),
        Text('Paired phones and browsers', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (server.config.devices.isEmpty)
          const Text('None yet.')
        else
          for (final d in server.config.devices)
            _DeviceTile(
              server: server,
              device: d,
              online: server.sessions.where((s) => s.device.id == d.id),
            ),
      ]),
      AsyncError(:final error, :final stackTrace) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ErrorNotice(
            reportOf(
              error,
              stackTrace,
              where: 'Start phone link',
              message: 'The phone link could not start: ${briefError(error)}',
            ),
            center: true,
            style: const TextStyle(),
          ),
        ),
      ),
      _ => const Center(child: CircularProgressIndicator()),
    };
  }
}

/// Start/stop the phone server now, and whether it starts with the app.
class _ServerControls extends ConsumerWidget {
  const _ServerControls({required this.running});

  final bool running;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final withApp =
        ref.watch(settingsProvider).value?.startServerWithApp ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        running
            ? OutlinedButton.icon(
                onPressed: () =>
                    ref.read(serverSwitchProvider.notifier).set(false),
                icon: const MoeIcon(MoeIcons.stop),
                label: const Text('Stop server'),
              )
            : FilledButton.icon(
                onPressed: () =>
                    ref.read(serverSwitchProvider.notifier).set(true),
                icon: const MoeIcon(MoeIcons.play),
                label: const Text('Start server'),
              ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Start the server with the app'),
          subtitle: const Text(
            'Off: phones reach this PC only after you press Start here.',
          ),
          value: withApp,
          onChanged: (v) {
            // Changes the next start only: keep the server as it is now.
            final now = ref.read(serverSwitchProvider);
            if (now == null) {
              ref.read(serverSwitchProvider.notifier).set(running);
            }
            ref.read(settingsProvider.notifier).setStartServerWithApp(v);
          },
        ),
      ],
    );
  }
}

class _Pairing extends StatefulWidget {
  const _Pairing({required this.server});

  final SyncServer server;

  @override
  State<_Pairing> createState() => _PairingState();
}

class _PairingState extends State<_Pairing> {
  PairingLink? _link;
  int _devicesBefore = 0;
  Timer? _tick;

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _devicesBefore = widget.server.config.devices.length;
    final link = await widget.server.startPairing();
    if (!mounted) return;
    setState(() => _link = link);
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _cancel() {
    widget.server.cancelPairing();
    _tick?.cancel();
    setState(() => _link = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final link = _link;
    final expires = widget.server.pairingExpires;

    if (link != null && expires == null) {
      // Used (a phone paired) or cancelled elsewhere.
      _tick?.cancel();
      final paired = widget.server.config.devices.length > _devicesBefore;
      return Card(
        child: ListTile(
          leading: MoeIcon(
            paired ? MoeIcons.done : MoeIcons.info,
            color: paired ? theme.colorScheme.primary : null,
          ),
          title: Text(paired ? 'Phone paired.' : 'Pairing ended.'),
          trailing: TextButton(
            onPressed: () => setState(() => _link = null),
            child: const Text('OK'),
          ),
        ),
      );
    }

    if (link == null || expires == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _start,
          icon: const MoeIcon(MoeIcons.qr),
          label: const Text('Pair a phone'),
        ),
      );
    }

    final left = expires.difference(DateTime.now());
    if (left.isNegative) {
      return Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.icon(
          onPressed: _start,
          icon: const MoeIcon(MoeIcons.reload),
          label: const Text('Code expired: show a new one'),
        ),
      );
    }
    final text = link.toString();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.all(12),
              child: QrImageView(data: text, size: 240),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Scan this with the Moe Mod Manager app',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The phone must be on the same network as this PC. The '
                    'code works once.',
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Expires in ${left.inMinutes}:'
                    '${(left.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () async {
                          await Clipboard.setData(ClipboardData(text: text));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Pairing link copied. Paste it in the app.',
                                ),
                              ),
                            );
                          }
                        },
                        icon: const MoeIcon(MoeIcons.copy),
                        label: const Text('Copy link'),
                      ),
                      TextButton(
                        onPressed: _cancel,
                        child: const Text('Cancel'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DeviceTile extends StatelessWidget {
  const _DeviceTile({
    required this.server,
    required this.device,
    required this.online,
  });

  final SyncServer server;
  final PairedDevice device;
  final Iterable<SyncSession> online;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final session = online.firstOrNull;
    String when(DateTime t) =>
        '${t.year}-${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')} '
        '${t.hour.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
    return Card(
      child: ListTile(
        leading: MoeIcon(
          device.kind == DeviceKind.browser ? MoeIcons.web : MoeIcons.phone,
          color: session != null ? theme.colorScheme.primary : null,
        ),
        title: Text(device.name),
        subtitle: Text(
          session != null
              ? 'Connected from ${session.address}'
              : device.lastSeen == null
              ? 'Paired ${when(device.pairedAt)}, not connected yet'
              : 'Last seen ${when(device.lastSeen!)}',
        ),
        trailing: TextButton(
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text('Remove ${device.name}?'),
                content: const Text(
                  'It is disconnected and must pair again to connect.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Remove'),
                  ),
                ],
              ),
            );
            if (ok ?? false) await server.revoke(device.id);
          },
          child: const Text('Remove'),
        ),
      ),
    );
  }
}

/// Reload settings: automatic reload, and the elevated key helper with
/// its state.
class _ReloadSettings extends ConsumerWidget {
  const _ReloadSettings();

  static const _delays = [300, 600, 1000, 2000, 5000];

  static String _seconds(int ms) =>
      ms < 1000 ? '${ms / 1000} s' : '${ms ~/ 1000} s';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final on = ref.watch(
      settingsProvider.select((s) => s.value?.elevatedKeys ?? false),
    );
    final helper = ref.watch(elevatedHelperProvider);
    final status = switch (helper) {
      AsyncLoading() => 'Starting… confirm the Windows prompt.',
      AsyncData(value: 'running') => 'Ready.',
      AsyncData(value: 'declined') =>
        'Windows prompt declined. The phone asks you to press the key instead.',
      AsyncData(value: 'failed') => 'Could not start the helper.',
      _ => null,
    };
    final auto = ref.watch(
      settingsProvider.select((s) => s.value?.autoReload ?? true),
    );
    final delay = ref.watch(
      settingsProvider.select(
        (s) => s.value?.reloadDelayMs ?? AppSettings.defaultReloadDelayMs,
      ),
    );
    final installs = ref.watch(
      settingsProvider.select(
        (s) => s.value?.phoneInstalls ?? PhoneInstallMode.auto,
      ),
    );
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            title: const Text('Mods sent from the phone'),
            subtitle: Text(switch (installs) {
              PhoneInstallMode.auto =>
                'The PC downloads and installs them at once: files that can '
                    'run programs are left out, and only a mod from the same '
                    'page is replaced. Undo works as usual.',
              PhoneInstallMode.autoIfClean =>
                'Installed at once, unless something needs a look (files '
                    'that run programs, a name clash, maybe another '
                    'version): then they wait for you here.',
              PhoneInstallMode.waitForPc =>
                'Downloaded, then they wait for you here with the usual '
                    'install dialog.',
            }),
            trailing: DropdownButton<PhoneInstallMode>(
              value: installs,
              items: const [
                DropdownMenuItem(
                  value: PhoneInstallMode.auto,
                  child: Text('Install (default)'),
                ),
                DropdownMenuItem(
                  value: PhoneInstallMode.autoIfClean,
                  child: Text('Install if clean'),
                ),
                DropdownMenuItem(
                  value: PhoneInstallMode.waitForPc,
                  child: Text('Wait for me'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  ref.read(settingsProvider.notifier).setPhoneInstalls(v);
                }
              },
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            value: auto,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setAutoReload(v),
            title: const Text('Reload mods automatically'),
            subtitle: const Text(
              'After the phone changes mods, press the reload key in the '
              'game. Off: a notice in the game says which key to press. The '
              "phone's Reload button works either way.",
            ),
          ),
          ListTile(
            title: const Text('Wait before reloading'),
            subtitle: const Text(
              'Quiet time after the last change from the phone. Changes '
              'within it make one reload and one notice.',
            ),
            trailing: DropdownButton<int>(
              value: _delays.contains(delay) ? delay : null,
              hint: Text('$delay ms'),
              items: [
                for (final ms in _delays)
                  DropdownMenuItem(
                    value: ms,
                    child: Text(
                      ms == AppSettings.defaultReloadDelayMs
                          ? '${_seconds(ms)} (default)'
                          : _seconds(ms),
                    ),
                  ),
              ],
              onChanged: (v) {
                if (v != null) {
                  ref.read(settingsProvider.notifier).setReloadDelay(v);
                }
              },
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            value: on,
            onChanged: (v) =>
                ref.read(settingsProvider.notifier).setElevatedKeys(v),
            title: const Text('Press keys in games run as administrator'),
            subtitle: const Text(
              'Lets the phone reload mods in ZZZ and Genshin, which run as '
              'administrator. Windows asks for permission once each time '
              'the app starts. Only the reload key and mod keys are pressed.',
            ),
          ),
          if (on && status != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(status, style: theme.textTheme.bodySmall),
                  ),
                  if (helper case AsyncData(value: 'declined' || 'failed'))
                    TextButton(
                      onPressed: () =>
                          ref.read(elevatedHelperProvider.notifier).retry(),
                      child: const Text('Try again'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The web remote: on/off, HTTP or HTTPS, the port, and a QR code with
/// the link for each LAN address.
class _WebRemote extends ConsumerStatefulWidget {
  const _WebRemote({required this.server});

  final SyncServer server;

  @override
  ConsumerState<_WebRemote> createState() => _WebRemoteState();
}

class _WebRemoteState extends ConsumerState<_WebRemote> {
  late Future<List<Uri>> _links;
  int _chosen = 0;
  final _port = TextEditingController();
  ({String code, DateTime expires})? _code;
  Timer? _tick;

  void _showCode() {
    final code = widget.server.showWebCode();
    setState(() => _code = code);
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  void _hideCode() {
    widget.server.cancelWebCode();
    _tick?.cancel();
    setState(() => _code = null);
  }

  Future<void> _newLink() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Make a new link?'),
        content: const Text(
          'The old link and QR code stop working, and every paired browser '
          'is removed. Browsers connect again by opening the new link.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('New link'),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    await widget.server.newWebLink();
    if (!mounted) return;
    setState(() {
      _links = widget.server.webLinks();
      _code = null;
    });
  }

  Widget _pairing(BuildContext context, List<Uri> links) {
    final theme = Theme.of(context);
    final code = _code;
    final live = code != null && widget.server.webCodeExpires != null;
    final left = live ? code.expires.difference(DateTime.now()) : null;
    if (code != null && (left == null || left.isNegative)) _tick?.cancel();
    return _LinkQr(
      links: links,
      chosen: links[_chosen.clamp(0, links.length - 1)],
      onChoose: (i) => setState(() => _chosen = i),
      extra: [
        Text(
          'Opening the link connects that browser: keep it to yourself. '
          'Anyone with it can control your mods.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        if (live && !left!.isNegative) ...[
          Text(
            'Typed the address by hand? Enter this code there:',
            style: theme.textTheme.bodyMedium,
          ),
          SelectableText(
            '${code.code.substring(0, 3)} ${code.code.substring(3)}',
            style: theme.textTheme.displaySmall?.copyWith(letterSpacing: 4),
          ),
          Text(
            'Works once. Expires in ${left.inMinutes}:'
            '${(left.inSeconds % 60).toString().padLeft(2, '0')}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (live && !left!.isNegative)
              TextButton(onPressed: _hideCode, child: const Text('Hide code'))
            else
              OutlinedButton.icon(
                onPressed: _showCode,
                icon: const MoeIcon(MoeIcons.code),
                label: const Text('Show a code'),
              ),
            TextButton.icon(
              onPressed: _newLink,
              icon: const MoeIcon(MoeIcons.reload),
              label: const Text('New link…'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          'If the router gives this PC a new address, the link changes: '
          'scan again. Reserving the address on the router avoids that.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }

  /// `AB:CD:…`, as browsers show it in the certificate details.
  static String _grouped(String hex) => [
    for (var i = 0; i + 1 < hex.length; i += 2)
      hex.substring(i, i + 2).toUpperCase(),
  ].join(':');

  @override
  void initState() {
    super.initState();
    _links = widget.server.webLinks();
  }

  @override
  void didUpdateWidget(_WebRemote old) {
    super.didUpdateWidget(old);
    if (old.server != widget.server) {
      _links = widget.server.webLinks();
      _chosen = 0;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    _port.dispose();
    super.dispose();
  }

  void _applyPort() {
    final port = int.tryParse(_port.text.trim());
    if (port == null || port < 1024 || port > 65535) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pick a port from 1024 to 65535.')),
      );
      return;
    }
    ref.read(settingsProvider.notifier).setWebPort(port);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider).value ?? const AppSettings();
    final server = widget.server;
    final controller = ref.read(settingsProvider.notifier);
    if (_port.text.isEmpty) _port.text = '${settings.webPort}';

    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            value: settings.webRemote,
            onChanged: controller.setWebRemote,
            title: const Text('Web remote'),
            subtitle: const Text(
              'Control mods from a browser on the same network: a tablet, '
              'an iPhone, another PC. Nothing to install. Changing these '
              'settings restarts the server, and phones reconnect.',
            ),
          ),
          if (settings.webRemote) ...[
            SwitchListTile(
              value: settings.webHttps,
              onChanged: controller.setWebHttps,
              title: const Text('Use HTTPS for the web remote'),
              subtitle: Text(
                settings.webHttps
                    ? 'The browser warns once about the certificate (this '
                          'PC made it itself). Accept it to continue. It '
                          'warns again if this PC gets a new address.'
                    : 'Off: plain HTTP. Others on the same network can read '
                          'mod names and what you switch, but not log in. '
                          'Fine at home; turn this on for shared or public '
                          'Wi-Fi.',
              ),
            ),
            ListTile(
              title: const Text('Port'),
              subtitle: Text(
                server.webError ??
                    'The link stays the same as long as the port and the '
                        "PC's address do.",
                style: server.webError == null
                    ? null
                    : TextStyle(color: theme.colorScheme.error),
              ),
              trailing: SizedBox(
                width: 180,
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _port,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        onSubmitted: (_) => _applyPort(),
                      ),
                    ),
                    TextButton(
                      onPressed: _applyPort,
                      child: const Text('Apply'),
                    ),
                  ],
                ),
              ),
            ),
            if (server.webCertFingerprint case final print?)
              ListTile(
                title: const Text('Certificate fingerprint (SHA-256)'),
                subtitle: SelectableText(
                  _grouped(print),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
                isThreeLine: true,
              ),
            FutureBuilder(
              future: _links,
              builder: (context, snap) {
                final links = snap.data ?? const <Uri>[];
                if (links.isEmpty) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: _pairing(context, links),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _LinkQr extends StatelessWidget {
  const _LinkQr({
    required this.links,
    required this.chosen,
    required this.onChoose,
    this.extra = const [],
  });

  final List<Widget> extra;
  final List<Uri> links;
  final Uri chosen;
  final ValueChanged<int> onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = chosen.toString();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(10),
          child: QrImageView(data: text, size: 180),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Scan with the camera, or open this link',
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              SelectableText(text, style: theme.textTheme.bodyLarge),
              const SizedBox(height: 8),
              if (links.length > 1)
                Wrap(
                  spacing: 8,
                  children: [
                    for (var i = 0; i < links.length; i++)
                      ChoiceChip(
                        label: Text(links[i].host),
                        selected: links[i] == chosen,
                        onSelected: (_) => onChoose(i),
                      ),
                  ],
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Link copied.')),
                    );
                  }
                },
                icon: const MoeIcon(MoeIcons.copy),
                label: const Text('Copy link'),
              ),
              const SizedBox(height: 8),
              ...extra,
            ],
          ),
        ),
      ],
    );
  }
}
