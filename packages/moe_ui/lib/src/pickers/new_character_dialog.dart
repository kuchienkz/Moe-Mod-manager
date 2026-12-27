import 'package:material_ui/material_ui.dart';
import 'package:moe_core/moe_core.dart';

import '../errors.dart';

/// Adds a character to the user's list. Gives back the one to use: the same,
/// or the one the list already had by that name. Else what went wrong.
typedef AddCharacter =
    Future<({GameCharacter? character, ErrorReport? error})> Function(
      GameCharacter character,
    );

/// Asks for the name of a character that is not in [game]'s list, starting
/// with [name]. Returns the character, or null if cancelled.
///
/// With [add], the dialog adds it to the list before it closes, and stays
/// open with the error if that fails.
Future<GameCharacter?> showNewCharacterDialog(
  BuildContext context, {
  required GameDefinition game,
  required String helper,
  String name = '',
  AddCharacter? add,
}) => showDialog<GameCharacter>(
  context: context,
  builder: (_) =>
      _NewCharacterDialog(game: game, helper: helper, name: name, add: add),
);

class _NewCharacterDialog extends StatefulWidget {
  const _NewCharacterDialog({
    required this.game,
    required this.helper,
    required this.name,
    required this.add,
  });

  final GameDefinition game;
  final String helper;
  final String name;
  final AddCharacter? add;

  @override
  State<_NewCharacterDialog> createState() => _NewCharacterDialogState();
}

class _NewCharacterDialogState extends State<_NewCharacterDialog> {
  late final _text = TextEditingController(text: widget.name);

  /// What is wrong with the name.
  String? _problem;

  /// Why it could not be added.
  ErrorReport? _error;
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _done() async {
    if (_busy) return;
    final name = _text.text.trim();
    final problem = widget.game.newCharacterProblem(name);
    if (problem != null) {
      setState(() => _problem = problem);
      return;
    }
    final character = GameCharacter.named(name);
    final add = widget.add;
    if (add == null) {
      Navigator.pop(context, character);
      return;
    }
    setState(() {
      _problem = null;
      _error = null;
      _busy = true;
    });
    final added = await add(character);
    if (!mounted) return;
    if (added.error case final error?) {
      setState(() {
        _error = error;
        _busy = false;
      });
      return;
    }
    Navigator.pop(context, added.character);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New character'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _text,
              autofocus: true,
              onSubmitted: (_) => _done(),
              decoration: InputDecoration(
                labelText: 'Name',
                helperText: widget.helper,
                helperMaxLines: 2,
                errorText: _problem,
                border: const OutlineInputBorder(),
              ),
            ),
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: ErrorNotice(error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _done,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
