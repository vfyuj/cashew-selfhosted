import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _operators = '+−×÷';

/// What is typed on the amount sheet. Pure, so the keypad, a hardware keyboard
/// and the tests share one set of rules.
@immutable
class CalculatorInput {
  const CalculatorInput(this.text,
      {this.replaceOnType = false, this.signed = false});

  /// Digits, [separator] and the four operators, exactly as shown.
  final String text;

  /// True right after an existing amount was opened: the next digit replaces
  /// it, an operator continues from it.
  final bool replaceOnType;

  /// A balance can be below zero, so a leading minus is allowed.
  final bool signed;

  static const separator = ',';

  factory CalculatorInput.of(double amount,
      {int decimals = 2, bool signed = false}) {
    if (amount == 0) return CalculatorInput('', signed: signed);
    var text = '${signed && amount < 0 ? '−' : ''}'
        '${amount.abs().toStringAsFixed(decimals)}';
    if (text.contains('.')) text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    return CalculatorInput(text.replaceFirst('.', separator),
        replaceOnType: true, signed: signed);
  }

  bool get isExpression =>
      text.replaceFirst(RegExp('^−'), '').contains(RegExp('[$_operators]'));

  /// A lone minus counts: the sum after it is still to be typed.
  bool get isNegative => isExpression ? value() < 0 : text.startsWith('−');

  /// The same sum on the other side of zero. An expression becomes its result.
  CalculatorInput negated({int decimals = 2}) {
    final plain = isExpression
        ? CalculatorInput.of(value(decimals: decimals),
                decimals: decimals, signed: true)
            .text
        : text;
    return CalculatorInput(
        plain.startsWith('−') ? plain.substring(1) : '−$plain',
        signed: true);
  }

  CalculatorInput press(String key, {int decimals = 2}) {
    final isOperator = _operators.contains(key);
    var x = replaceOnType && !isOperator && key != '⌫' ? '' : text;
    final last = x.split(RegExp('[$_operators]')).last;
    if (key == '⌫') {
      if (x.isNotEmpty) x = x.substring(0, x.length - 1);
    } else if (isOperator) {
      if (x.isEmpty || x == '−') {
        return signed && key == '−'
            ? CalculatorInput('−', signed: signed)
            : this;
      }
      x = x.replaceFirst(RegExp('[$_operators$separator]\$'), '') + key;
    } else if (key == separator) {
      if (decimals == 0 || last.contains(separator)) return this;
      x += last.isEmpty ? '0$separator' : separator;
    } else {
      final comma = last.indexOf(separator);
      if (comma >= 0 && last.length - comma - 1 >= decimals) return this;
      if (comma < 0 && last.length >= 12) return this;
      if (x.length > 30) return this;
      x = (last == '0' ? x.substring(0, x.length - 1) : x) + key;
    }
    return CalculatorInput(x, signed: signed);
  }

  /// Multiplication and division first. An unfinished last operator is
  /// ignored, and dividing by zero gives zero.
  double value({int decimals = 2}) {
    final body = text.replaceFirst(RegExp('[$_operators$separator]+\$'), '');
    if (body.isEmpty) return 0;
    final numbers = [
      for (final part in body.split(RegExp('[$_operators]')))
        double.tryParse(part.replaceFirst(separator, '.')) ?? 0
    ];
    final signs = [
      for (final match in RegExp('[$_operators]').allMatches(body)) match[0]!
    ];
    for (var i = 0; i < signs.length;) {
      if (signs[i] == '×' || signs[i] == '÷') {
        final a = numbers[i], b = numbers.removeAt(i + 1);
        numbers[i] = signs.removeAt(i) == '×' ? a * b : (b == 0 ? 0 : a / b);
      } else {
        i++;
      }
    }
    var result = numbers.first;
    for (final (i, sign) in signs.indexed) {
      result += sign == '+' ? numbers[i + 1] : -numbers[i + 1];
    }
    return double.parse(result.toStringAsFixed(decimals));
  }
}

class UiKeypad extends StatefulWidget {
  const UiKeypad({
    super.key,
    required this.input,
    required this.onChanged,
    required this.color,
    this.onDone,
    this.decimals = 2,
  });

  final CalculatorInput input;
  final ValueChanged<CalculatorInput> onChanged;
  final VoidCallback? onDone;
  final Color color;
  final int decimals;

  @override
  State<UiKeypad> createState() => _UiKeypadState();
}

class _UiKeypadState extends State<UiKeypad> {
  static const keys = [
    ['1', '2', '3', '÷'],
    ['4', '5', '6', '×'],
    ['7', '8', '9', '−'],
    [CalculatorInput.separator, '0', '⌫', '+'],
  ];

  // Two keys can arrive between frames, before the parent hands the first one
  // back, so the latest input is kept here.
  late CalculatorInput _input = widget.input;

  @override
  void didUpdateWidget(UiKeypad old) {
    super.didUpdateWidget(old);
    _input = widget.input;
  }

  void _press(String key) {
    _input = _input.press(key, decimals: widget.decimals);
    widget.onChanged(_input);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      widget.onDone?.call();
      return KeyEventResult.handled;
    }
    final key = event.logicalKey == LogicalKeyboardKey.backspace
        ? '⌫'
        : const {
              '.': CalculatorInput.separator,
              ',': CalculatorInput.separator,
              '*': '×',
              '/': '÷',
              '-': '−',
              '+': '+',
            }[event.character] ??
            (RegExp(r'^\d$').hasMatch(event.character ?? '')
                ? event.character
                : null);
    if (key == null) return KeyEventResult.ignored;
    _press(key);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final low = MediaQuery.sizeOf(context).height <= 800;
    return Focus(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final row in keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              for (final (i, key) in row.indexed)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 5),
                    child: UiPress(
                      radius: 31,
                      label: key == '⌫' ? "delete".tr() : null,
                      onTap: () => _press(key),
                      child: Container(
                        height: low ? 52 : 62,
                        alignment: Alignment.center,
                        child: i == 3
                            ? Container(
                                height: 52,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                    color: widget.color,
                                    borderRadius: BorderRadius.circular(26)),
                                child: Text(key, style: UiText.style(22)),
                              )
                            : key == '⌫'
                                ? const Icon(Icons.backspace_outlined, size: 24)
                                : Text(key, style: UiText.style(27)),
                      ),
                    ),
                  ),
                ),
            ]),
          ),
      ]),
    );
  }
}
