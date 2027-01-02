import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/material.dart';

/// A text field of the sheets. It grows with long text.
class UiField extends StatelessWidget {
  const UiField({
    super.key,
    required this.controller,
    required this.hint,
    this.maxLength,
    this.color = Colors.white,
    this.ink = Colors.black,
    this.autofocus = false,
    this.maxLines = 4,
    this.keyboard,
    this.onSubmitted,
    this.onChanged,
    this.radius = 22,
    this.action = TextInputAction.done,
    this.hidden = false,
    this.fixed = false,
    this.exact = false,
    this.autofill = const [],
  });

  /// A password.
  final bool hidden;

  /// Shown, but not for changing.
  final bool fixed;

  /// An address or a login: no capital letter and no corrections.
  final bool exact;
  final Iterable<String> autofill;

  final TextEditingController controller;
  final String hint;
  final int? maxLength;
  final int maxLines;
  final Color color, ink;
  final bool autofocus;
  final TextInputType? keyboard;
  final ValueChanged<String>? onSubmitted, onChanged;
  final double radius;
  final TextInputAction action;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        minLines: 1,
        maxLines: hidden ? 1 : maxLines,
        maxLength: maxLength,
        obscureText: hidden,
        readOnly: fixed,
        autofillHints: autofill,
        autocorrect: !hidden && !exact,
        enableSuggestions: !hidden && !exact,
        keyboardType: keyboard ?? TextInputType.text,
        textInputAction: action,
        onChanged: onChanged,
        textCapitalization: hidden || exact
            ? TextCapitalization.none
            : TextCapitalization.sentences,
        onSubmitted: onSubmitted,
        cursorColor: ink,
        style: UiText.style(17, height: 1.3, color: ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: UiText.style(17,
              height: 1.3,
              color: ink == Colors.black
                  ? UiColors.muted
                  : ink.withValues(alpha: .7)),
          counterText: '',
          filled: true,
          fillColor: color,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(radius),
              borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(radius),
              borderSide: BorderSide(width: 2, color: ink)),
        ),
      );
}

/// What is wrong with the fields above it. Takes no place while all is well.
class UiFieldError extends StatelessWidget {
  const UiFieldError(this.text, {super.key});

  final String? text;

  @override
  Widget build(BuildContext context) => text == null
      ? const SizedBox.shrink()
      : Semantics(
          liveRegion: true,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 6, 2),
            child: Text(text!,
                style: UiText.style(15, height: 1.35, color: UiColors.red)),
          ),
        );
}

/// Asks for a few words. Null means it was dismissed; it is never empty.
Future<String?> askText(BuildContext context,
    {required String title,
    required String hint,
    required String action,
    String? note,
    String initial = '',
    bool exact = false,
    TextInputType? keyboard,
    int? maxLength}) async {
  final text = TextEditingController(text: initial);
  final answer = await showUiSheet<String>(
    context,
    title: title,
    builder: (sheet) {
      void done() {
        final words = text.text.trim();
        if (words.isNotEmpty) Navigator.pop(sheet, words);
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiField(
              controller: text,
              hint: hint,
              color: UiColors.page,
              autofocus: true,
              exact: exact,
              keyboard: keyboard,
              maxLength: maxLength,
              onSubmitted: (_) => done()),
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 10, 6, 0),
              child: Text(note, style: UiText.small),
            ),
          const SizedBox(height: 12),
          UiAction(action, onTap: done),
        ],
      );
    },
  );
  // The sheet still draws the field while it closes.
  Future.delayed(const Duration(seconds: 1), text.dispose);
  return answer;
}
