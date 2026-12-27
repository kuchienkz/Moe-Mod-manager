import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';
import 'package:moe_core/moe_core.dart';

import '../platform/game_bridge.dart';

/// Dev panel to check key presses: names a process (a game, or Notepad
/// for a dry run), waits so you can bring it to the front, then presses a
/// 3DMigoto key spec in it and shows what happened.
class KeyPressTestPanel extends StatefulWidget {
  const KeyPressTestPanel({super.key});

  @override
  State<KeyPressTestPanel> createState() => _KeyPressTestPanelState();
}

class _KeyPressTestPanelState extends State<KeyPressTestPanel> {
  final _exe = TextEditingController(text: 'notepad.exe');
  final _key = TextEditingController(text: 'x');
  int _countdown = 0;
  String _result = '';
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _exe.dispose();
    _key.dispose();
    super.dispose();
  }

  GameDefinition get _target => GameDefinition(
    id: 'dev',
    name: 'Dev target',
    importer: '',
    executables: [_exe.text.trim()],
    categories: const [],
  );

  Future<void> _find() async {
    final info = await GameProcessBridge.find(_target);
    setState(() {
      _result = info == null
          ? 'Not running.'
          : 'pid ${info.pid} · window ${info.hasWindow} · '
                'front ${info.foreground} · elevated ${info.elevated}';
    });
  }

  void _start() {
    final spec = KeySpec.tryParse(_key.text);
    if (spec == null) {
      setState(() => _result = 'Unknown key spec.');
      return;
    }
    setState(() => _countdown = 5);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) async {
      if (_countdown > 1) {
        setState(() => _countdown--);
        return;
      }
      t.cancel();
      final outcome = await GameProcessBridge.press(_target, spec);
      if (!mounted) return;
      setState(() {
        _countdown = 0;
        _result = '${spec.label}: ${outcome.name}';
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Key press test', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Press, then bring the process to the front within 5 s.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _exe,
                    decoration: const InputDecoration(
                      labelText: 'Process',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _key,
                    decoration: const InputDecoration(
                      labelText: 'Key (3DMigoto spec)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _countdown > 0 ? null : _start,
                  icon: const MoeIcon(MoeIcons.hotkey),
                  label: Text(
                    _countdown > 0 ? 'Pressing in $_countdown…' : 'Press',
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(onPressed: _find, child: const Text('Find')),
                const SizedBox(width: 16),
                Expanded(child: SelectableText(_result)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
