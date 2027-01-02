import 'dart:math';

import 'package:cashew_selfhosted/struct/iconObjects.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The ready colours in one line that scrolls, and at its far right a dot for a
/// custom one. Opens with the chosen colour in view.
class ColorDots extends StatefulWidget {
  const ColorDots(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.onCustom,
      this.colors = UiColors.swatches});

  final Color value;
  final List<Color> colors;
  final ValueChanged<Color> onChanged;
  final VoidCallback onCustom;

  @override
  State<ColorDots> createState() => _ColorDotsState();
}

class _ColorDotsState extends State<ColorDots> {
  static const _size = 52.0, _gap = 6.0, _side = 12.0;
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final at = widget.colors.indexOf(widget.value);
      final left = _side +
          (at < 0 ? widget.colors.length : at) * (_size + _gap) +
          _size / 2;
      final position = _scroll.position;
      _scroll.jumpTo((left - position.viewportDimension / 2)
          .clamp(0, position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = widget.value, custom = !widget.colors.contains(value);
    return SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(_side, 16, _side, 8),
      child: Row(
        spacing: _gap,
        children: [
          for (final (i, color) in widget.colors.indexed)
            _dot(
                '${"color".tr()} ${i + 1}',
                color == value,
                () => widget.onChanged(color),
                BoxDecoration(color: color, shape: BoxShape.circle)),
          _dot(
            "custom-color".tr(),
            custom,
            widget.onCustom,
            const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(colors: [
                Color(0xfff6b8b8),
                Color(0xfffbdc9c),
                Color(0xffc9e8b4),
                Color(0xffa9dcdc),
                Color(0xffb9c4f2),
                Color(0xffe2b6ea),
                Color(0xfff6b8b8),
              ]),
            ),
            CircleAvatar(
                radius: 10, backgroundColor: custom ? value : Colors.white),
          ),
        ],
      ),
    );
  }

  Widget _dot(String label, bool selected, VoidCallback onTap,
          BoxDecoration decoration,
          [Widget? child]) =>
      UiPress(
        label: label,
        selected: selected,
        radius: 30,
        onTap: onTap,
        child: Container(
          width: _size,
          height: _size,
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
                width: 3, color: selected ? Colors.black : Colors.transparent),
          ),
          child: OverflowBox(
            maxWidth: selected ? 38 : 48,
            maxHeight: selected ? 38 : 48,
            child: Container(
                alignment: Alignment.center,
                decoration: decoration,
                child: child),
          ),
        ),
      );
}

/// Hue on the slider, saturation and lightness on the field, or a typed code.
/// The field offers no dark colours: black text has to stay readable on them.
/// A typed dark code is kept as it is and shown the way [UiTone] draws it.
Future<Color?> pickCustomColor(BuildContext context,
        {required Color initial, required String name, required Widget icon}) =>
    showUiSheet<Color>(context,
        title: "custom-color".tr(),
        builder: (_) => _CustomColor(initial: initial, name: name, icon: icon));

class _CustomColor extends StatefulWidget {
  const _CustomColor(
      {required this.initial, required this.name, required this.icon});

  final Color initial;
  final String name;
  final Widget icon;

  @override
  State<_CustomColor> createState() => _CustomColorState();
}

class _CustomColorState extends State<_CustomColor> {
  static const lightest = .92, darkest = .65;
  late Color _color = widget.initial;
  late HSLColor _hsl = _onField(_color);
  late final _code = TextEditingController(text: _codeOf(_color));

  static HSLColor _onField(Color color) {
    final shown = HSLColor.fromColor(UiTone.of(color).color);
    return shown.withLightness(shown.lightness.clamp(darkest, lightest));
  }

  static String _codeOf(Color color) => uiHex(color).substring(4).toUpperCase();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _set(HSLColor hsl) => setState(() {
        _hsl = hsl;
        _color = hsl.toColor();
        _code.text = _codeOf(_color);
      });

  void _pick(Offset at, Size size) =>
      _set(_hsl.withSaturation((at.dx / size.width).clamp(0, 1)).withLightness(
          lightest - (at.dy / size.height).clamp(0, 1) * (lightest - darkest)));

  void _typed(String code) {
    if (code.length != 6) return;
    setState(() {
      _color = Color(0xff000000 | int.parse(code, radix: 16));
      _hsl = _onField(_color);
    });
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 76,
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
                color: UiTone.of(_color).color,
                borderRadius: BorderRadius.circular(24)),
            child: Row(children: [
              widget.icon,
              const SizedBox(width: 12),
              Expanded(
                child: Text(widget.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.style(20,
                        bold: true, color: UiTone.of(_color).ink)),
              ),
            ]),
          ),
          SizedBox(
            height: 190,
            child: LayoutBuilder(builder: (context, box) {
              final size = box.biggest;
              return Semantics(
                label: "custom-color".tr(),
                child: GestureDetector(
                  dragStartBehavior: DragStartBehavior.down,
                  onTapDown: (d) => _pick(d.localPosition, size),
                  onPanUpdate: (d) => _pick(d.localPosition, size),
                  // Keeps the sheet from taking a vertical drag for itself.
                  onVerticalDragUpdate: (d) => _pick(d.localPosition, size),
                  child: CustomPaint(painter: _FieldPainter(_hsl)),
                ),
              );
            }),
          ),
          const SizedBox(height: 12),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 34,
              trackShape: _HueTrack(),
              thumbColor: _hsl.withSaturation(.8).withLightness(.7).toColor(),
              overlayShape: SliderComponentShape.noOverlay,
              thumbShape: const _RingThumb(),
            ),
            child: Slider(
              max: 359,
              value: _hsl.hue.clamp(0, 359),
              onChanged: (hue) => _set(_hsl.withHue(hue)),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: "enter-color-code".tr(),
            child: TextField(
              controller: _code,
              onChanged: _typed,
              style: UiText.row,
              autocorrect: false,
              enableSuggestions: false,
              inputFormatters: [ColorCodeFormatter()],
              decoration: InputDecoration(
                hintText: "enter-color-code".tr(),
                prefixIcon:
                    const Icon(Icons.numbers_rounded, color: UiColors.muted),
              ),
            ),
          ),
          const SizedBox(height: 14),
          UiAction("done".tr(), onTap: () => Navigator.pop(context, _color)),
        ],
      );
}

/// Keeps the six digits of a colour code. A pasted code may come with "#", or
/// with "0x" and the opacity in front.
class ColorCodeFormatter extends TextInputFormatter {
  static String _digits(String text) {
    final digits = text
        .trim()
        .replaceFirst(RegExp('^(#|0x)', caseSensitive: false), '')
        .replaceAll(RegExp('[^0-9a-fA-F]'), '')
        .toUpperCase();
    return RegExp(r'^\s*0x', caseSensitive: false).hasMatch(text) &&
            digits.length == 8
        ? digits.substring(2)
        : digits;
  }

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final all = _digits(newValue.text);
    final text = all.substring(0, min(6, all.length));
    final end = newValue.selection.end;
    final caret = end < 0 || end >= newValue.text.length
        ? text.length
        : min(text.length, _digits(newValue.text.substring(0, end)).length);
    return TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: caret));
  }
}

class _FieldPainter extends CustomPainter {
  const _FieldPainter(this.hsl);

  final HSLColor hsl;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(24)));
    Shader row(double lightness) => LinearGradient(colors: [
          hsl.withSaturation(0).withLightness(lightness).toColor(),
          hsl.withSaturation(1).withLightness(lightness).toColor(),
        ]).createShader(box);
    canvas.drawRect(box, Paint()..shader = row(_CustomColorState.darkest));
    canvas.saveLayer(box, Paint());
    canvas.drawRect(box, Paint()..shader = row(_CustomColorState.lightest));
    canvas.drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Colors.black, Colors.transparent],
          ).createShader(box));
    canvas.restore();
    canvas.restore();
    final down = (_CustomColorState.lightest - hsl.lightness) /
        (_CustomColorState.lightest - _CustomColorState.darkest);
    final at = Offset(
      size.width * hsl.saturation.clamp(.05, .95),
      size.height * down.clamp(.09, .91),
    );
    canvas.drawCircle(at, 17, Paint()..color = Colors.white);
    canvas.drawCircle(at, 13, Paint()..color = hsl.toColor());
  }

  @override
  bool shouldRepaint(_FieldPainter old) => old.hsl != hsl;
}

class _HueTrack extends RoundedRectSliderTrackShape {
  @override
  void paint(PaintingContext context, Offset offset,
      {required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required Animation<double> enableAnimation,
      required TextDirection textDirection,
      required Offset thumbCenter,
      Offset? secondaryOffset,
      bool isDiscrete = false,
      bool isEnabled = false,
      double additionalActiveTrackHeight = 0}) {
    final box = Rect.fromLTWH(offset.dx,
        offset.dy + (parentBox.size.height - 34) / 2, parentBox.size.width, 34);
    context.canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(17)),
      Paint()
        ..shader = LinearGradient(colors: [
          for (var hue = 0.0; hue <= 360; hue += 60)
            HSLColor.fromAHSL(1, hue, .8, .75).toColor(),
        ]).createShader(box),
    );
  }
}

class _RingThumb extends SliderComponentShape {
  const _RingThumb();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size.square(34);

  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    context.canvas
      ..drawCircle(center, 17, Paint()..color = Colors.white)
      ..drawCircle(center, 13, Paint()..color = sliderTheme.thumbColor!);
  }
}

/// A picture from the set, or the last emoji typed on the keyboard.
typedef UiIconChoice = ({String? asset, String? emoji});

/// The last emoji in [text], or null. Ordinary letters are not accepted.
String? lastEmoji(String text) {
  final emoji = RegExp(
      r'\p{Extended_Pictographic}|\p{Regional_Indicator}|\u20e3',
      unicode: true);
  for (final symbol in text.characters.toList().reversed) {
    if (emoji.hasMatch(symbol)) return symbol;
  }
  return null;
}

class IconGrid extends StatefulWidget {
  const IconGrid(
      {super.key,
      required this.value,
      required this.onChanged,
      required this.color,
      this.height = 330,
      this.emoji = true});

  /// Accounts have no place to keep an emoji.
  final bool emoji;

  final UiIconChoice value;
  final ValueChanged<UiIconChoice> onChanged;
  final Color color;
  final double height;

  @override
  State<IconGrid> createState() => _IconGridState();
}

class _IconGridState extends State<IconGrid> {
  late final _emoji = TextEditingController(text: widget.value.emoji ?? '');
  late final _scroll = ScrollController(
    initialScrollOffset: max(
        0,
        (iconObjects.indexWhere((e) => e.icon == widget.value.asset) ~/ 5) *
                70.0 -
            70),
  );

  @override
  void dispose() {
    _emoji.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _typed(String text) {
    final emoji = lastEmoji(text);
    _emoji.value = TextEditingValue(
        text: emoji ?? '',
        selection: TextSelection.collapsed(offset: emoji?.length ?? 0));
    if (emoji != null) widget.onChanged((asset: null, emoji: emoji));
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        if (widget.emoji) ...[
          TextField(
            controller: _emoji,
            onChanged: _typed,
            style: UiText.row,
            decoration: InputDecoration(
              hintText: "emoji-from-keyboard".tr(),
              prefixIcon: const Icon(Icons.sentiment_satisfied_alt_outlined,
                  color: UiColors.muted),
            ),
          ),
          const SizedBox(height: 10),
        ],
        SizedBox(
          height: widget.height,
          child: GridView.builder(
            controller: _scroll,
            itemCount: iconObjects.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 5,
                mainAxisExtent: 64,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6),
            itemBuilder: (context, i) {
              final item = iconObjects[i];
              final on = item.icon == widget.value.asset;
              return UiPress(
                label: item.mostLikelyCategoryName ??
                    item.icon.replaceFirst('.png', ''),
                selected: on,
                onTap: () {
                  _emoji.clear();
                  widget.onChanged((asset: item.icon, emoji: null));
                },
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                      color: on ? widget.color : null,
                      borderRadius: BorderRadius.circular(20)),
                  child: UiPicture(asset: item.icon, size: 36),
                ),
              );
            },
          ),
        ),
      ]);
}
