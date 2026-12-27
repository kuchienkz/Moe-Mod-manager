import 'package:material_ui/material_ui.dart';

import 'icons/moe_icon.dart';
import 'icons/moe_icons.dart';

import 'theme/moe_colors.dart';

/// A search field with a clear button, the same in both apps.
class SearchBox extends StatelessWidget {
  const SearchBox({
    super.key,
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  /// After the clear button emptied the field.
  final VoidCallback? onClear;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: color, width: width),
        );
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => TextField(
        controller: controller,
        autofocus: autofocus,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: TextInputAction.search,
        style: Theme.of(context).textTheme.bodyMedium,
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.card,
          hintText: hint,
          hintMaxLines: 1,
          prefixIcon: MoeIcon(MoeIcons.find, size: 20, color: c.sub),
          enabledBorder: border(c.line),
          focusedBorder: border(c.text, 2),
          suffixIcon: controller.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear',
                  onPressed: () {
                    controller.clear();
                    onClear?.call();
                  },
                  icon: const MoeIcon(MoeIcons.close, size: 18),
                ),
        ),
      ),
    );
  }
}

/// `Only on`: hides the mods that are off.
class OnlyOnButton extends StatelessWidget {
  const OnlyOnButton({super.key, required this.on, required this.onChanged});

  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = MoeColors.of(context);
    return Semantics(
      toggled: on,
      child: OutlinedButton(
        onPressed: () => onChanged(!on),
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          backgroundColor: on ? c.raised : null,
          side: BorderSide(color: on ? c.text : c.line, width: on ? 2 : 1),
        ),
        child: const Text('Only on', maxLines: 1),
      ),
    );
  }
}
