import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:moe_ui/moe_ui.dart';

import '../platform/toast.dart';

/// Dev panel to check the in-game toast over a real game: pick a message,
/// press Show, switch to the game before the countdown ends.
class ToastTestPanel extends StatefulWidget {
  const ToastTestPanel({super.key});

  @override
  State<ToastTestPanel> createState() => _ToastTestPanelState();
}

class _ToastTestPanelState extends State<ToastTestPanel> {
  static const _presets = [
    'Mod changed, press F10 to apply',
    'Ellen: Maid outfit enabled · reloaded',
    '3 mods changed from phone · reloaded',
    'Raiden Shogun: Summer dress disabled · reloaded',
  ];

  final _text = TextEditingController(text: _presets.first);
  int _delaySeconds = 5;
  int _durationSeconds = 3;
  ToastPosition _position = ToastPosition.top;
  int _countdown = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _start() {
    _timer?.cancel();
    if (_delaySeconds == 0) {
      _fire();
      return;
    }
    setState(() => _countdown = _delaySeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (_countdown <= 1) {
        t.cancel();
        setState(() => _countdown = 0);
        _fire();
      } else {
        setState(() => _countdown--);
      }
    });
  }

  void _fire() {
    GameToast.show(
      _text.text,
      duration: Duration(seconds: _durationSeconds),
      position: _position,
    );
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
            Text('In-game toast test', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Press Show, then switch to the game before the countdown ends.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              decoration: const InputDecoration(
                labelText: 'Message',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in _presets)
                  ActionChip(
                    label: Text(p),
                    onPressed: () => setState(() => _text.text = p),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 24,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _Choice(
                  label: 'Delay',
                  value: _delaySeconds,
                  options: const [0, 3, 5, 10],
                  format: (v) => '$v s',
                  onChanged: (v) => setState(() => _delaySeconds = v),
                ),
                _Choice(
                  label: 'Duration',
                  value: _durationSeconds,
                  options: const [2, 3, 5, 10],
                  format: (v) => '$v s',
                  onChanged: (v) => setState(() => _durationSeconds = v),
                ),
                SegmentedButton<ToastPosition>(
                  segments: const [
                    ButtonSegment(value: ToastPosition.top, label: Text('Top')),
                    ButtonSegment(
                      value: ToastPosition.bottom,
                      label: Text('Bottom'),
                    ),
                  ],
                  selected: {_position},
                  onSelectionChanged: (s) =>
                      setState(() => _position = s.single),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: _countdown > 0 ? null : _start,
                  icon: const MoeIcon(MoeIcons.bell),
                  label: Text(
                    _countdown > 0 ? 'Showing in $_countdown…' : 'Show',
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () {
                    _timer?.cancel();
                    setState(() => _countdown = 0);
                    GameToast.hide();
                  },
                  child: const Text('Hide'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.label,
    required this.value,
    required this.options,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final int value;
  final List<int> options;
  final String Function(int) format;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('$label  '),
        DropdownButton<int>(
          value: value,
          items: [
            for (final o in options)
              DropdownMenuItem(value: o, child: Text(format(o))),
          ],
          onChanged: (v) => onChanged(v ?? value),
        ),
      ],
    );
  }
}
