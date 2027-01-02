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
  });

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
        maxLines: maxLines,
        maxLength: maxLength,
        keyboardType: keyboard ?? TextInputType.text,
        textInputAction: action,
        onChanged: onChanged,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: onSubmitted,
        cursorColor: ink,
        style: UiText.style(17, height: 1.3, color: ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: UiText.style(17, height: 1.3, 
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
