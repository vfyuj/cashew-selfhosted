/// The look of the redesign: one light theme, no user-selectable accents.
/// Decisions behind these numbers: specs/11-redesign.md.
library;

import 'dart:math';

import 'package:flutter/material.dart';

abstract final class UiColors {
  static const base = Color(0xff000000);
  static const page = Color(0xfff2f2f2);
  static const sheet = Color(0xffffffff);
  static const dark = Color(0xff2d2d2d);

  /// Controls that lie directly on the black base.
  static const onBase = Color(0xff232323);
  static const lilac = Color(0xffecdcf5);
  static const mint = Color(0xffcde5e0);
  static const peach = Color(0xfffddfb3);
  static const deepLilac = Color(0xffd9bfe8);
  static const deepMint = Color(0xffa9d3ca);
  static const accountLilac = Color(0xffdcc4ea);

  /// Only for overspending, destructive results and form errors.
  static const red = Color(0xffc8141d);
  static const muted = Color(0xff6a6a6a);
  static const faint = Color(0xff8a8a8a);
  static const divider = Color(0xffececec);

  /// The ready-made colours of a category or a goal, the same fourteen as in
  /// the original Cashew. Cards show them softened, see [UiTone.of].
  static const swatches = [
    Color(0xff66bb6a),
    Color(0xff26a69a),
    Color(0xff26c6da),
    Color(0xff42a5f5),
    Color(0xff3f51b5),
    Color(0xff7e57c2),
    Color(0xffab47bc),
    Color(0xffef5350),
    Color(0xffffa726),
    Color(0xffffee58),
    Color(0xffff7043),
    Color(0xff8d6e63),
    Color(0xffbdbdbd),
    Color(0xff78909c),
  ];
  static const category = Color(0xff7e57c2), goal = Color(0xff26a69a);

  /// The ready-made colours of an account. Each stands for the brand colours
  /// of several European and American banks: specs/11-redesign.md.
  static final accountSwatches = [
    for (final tone in UiTone.banks.values) tone.color
  ];
  static const account = Color(0xff1f6fd6);
}

/// A card colour with the two shades its rays are drawn in.
@immutable
class UiTone {
  const UiTone(this.color, this.ray, this.lightRay, [this.ink = Colors.black]);

  final Color color, ray, lightRay, ink;

  /// Bank colours are shown as they are, not softened: the card has to look
  /// like the one in the wallet. The rays must also be visible on [asMain].
  static const banks = {
    0xff191c1f: UiTone(Color(0xff191c1f), Color(0xff555b62), Color(0xff8f969d),
        Colors.white),
    0xffe0101e: UiTone(Color(0xffe0101e), Color(0xfff0525b), Color(0xffff9a9f),
        Colors.white),
    0xffff6f61:
        UiTone(Color(0xffff6f61), Color(0xffe8503f), Color(0xffffa99f)),
    0xffff6f0f:
        UiTone(Color(0xffff6f0f), Color(0xffe05a00), Color(0xffffa763)),
    0xfffee600:
        UiTone(Color(0xfffee600), Color(0xffe8c600), Color(0xfffff38a)),
    0xff9fe870:
        UiTone(Color(0xff9fe870), Color(0xff7ccb4b), Color(0xffcdf5b0)),
    0xff53b33c:
        UiTone(Color(0xff53b33c), Color(0xff3b9127), Color(0xff95d782)),
    0xff007a53: UiTone(Color(0xff007a53), Color(0xff2fa57c), Color(0xff5fbb9a),
        Colors.white),
    0xff14b8ac:
        UiTone(Color(0xff14b8ac), Color(0xff0e9389), Color(0xff78ded5)),
    0xff00aeef:
        UiTone(Color(0xff00aeef), Color(0xff008cc7), Color(0xff7ad6f8)),
    0xff1f6fd6: UiTone(Color(0xff1f6fd6), Color(0xff5c9bef), Color(0xff86b4f4),
        Colors.white),
    0xff0b2f7a: UiTone(Color(0xff0b2f7a), Color(0xff3f66be), Color(0xff8faae6),
        Colors.white),
    0xff5a2a82: UiTone(Color(0xff5a2a82), Color(0xff8b59b8), Color(0xffc09edf),
        Colors.white),
    0xffffa8cd:
        UiTone(Color(0xffffa8cd), Color(0xfff27fb0), Color(0xffffd1e4)),
  };

  /// The card of the main account: black, with the upper ray of its own colour
  /// and the lower one almost white.
  UiTone get asMain => UiTone(UiColors.dark, ray,
      Color.lerp(lightRay, Colors.white, .75)!, Colors.white);

  /// Black and grey would be lost on the black base without a lighter shade.
  Color get onBase =>
      ink == Colors.white && HSLColor.fromColor(color).saturation < .2
          ? const Color(0xff3a3a3a)
          : color;

  static const _known = {
    ...banks,
    0xffecdcf5: UiTone(UiColors.lilac, Color(0xffd2b5e3), Color(0xfff7effb)),
    0xffcde5e0: UiTone(UiColors.mint, Color(0xffa3cdc4), Color(0xffe4f2ef)),
    0xfffddfb3: UiTone(UiColors.peach, Color(0xfff6c582), Color(0xfffeeed5)),
    0xffd9bfe8: UiTone(UiColors.deepLilac, Color(0xffb993cf), UiColors.lilac),
    0xffa9d3ca: UiTone(UiColors.deepMint, Color(0xff7db5a8), UiColors.mint),
    0xffdcc4ea:
        UiTone(UiColors.accountLilac, Color(0xffc5a3d9), UiColors.lilac),
    0xff2d2d2d:
        UiTone(UiColors.dark, Color(0xffc9a9dc), UiColors.lilac, Colors.white),
  };

  /// Colours chosen in version 2 can be too dark for black text. They keep
  /// their hue and become a pastel; the stored value is never rewritten.
  factory UiTone.of(Color source) {
    final known = _known[source.toARGB32()];
    if (known != null) return known;
    var hsl = HSLColor.fromColor(source.withValues(alpha: 1));
    if (hsl.lightness < .65) {
      hsl = hsl
          .withSaturation(min(hsl.saturation, .7))
          .withLightness(.72 + hsl.lightness * .2);
    }
    return UiTone(
      hsl.toColor(),
      hsl
          .withSaturation(hsl.saturation * .8)
          .withLightness(max(0, hsl.lightness - .15))
          .toColor(),
      hsl.withLightness(min(.96, hsl.lightness + .07)).toColor(),
    );
  }

  /// Reads the hex string the database stores. Null means "no colour chosen".
  factory UiTone.parse(String? stored) => UiTone.of(uiColor(stored));

  @override
  bool operator ==(Object other) =>
      other is UiTone && other.color == color && other.ray == ray;

  @override
  int get hashCode => Object.hash(color, ray);
}

abstract final class UiShape {
  static const pageRadius = 46.0;
  static const sheetRadius = 42.0;
  static const boxRadius = 30.0;
  static const cardRadius = 34.0;
  static const accountRadius = 20.0;

  /// The side ratio of a bank card (85.6 x 53.98 mm).
  static const cardRatio = 85.6 / 53.98;
  static const navHeight = 82.0;
  static const actionHeight = 66.0;
  static const roundButton = 56.0;
  static const plusSize = 60.0;
  static const plusRadius = 18.0;
  static const plusInset = 15.0;
  static const side = 8.0;
  static const gap = 8.0;

  static const wide = 700.0;
  static const twoColumns = 1000.0;
}

abstract final class UiMotion {
  static const curve = Cubic(.3, .9, .3, 1);
  static const layer = Duration(milliseconds: 500);
  static const sheet = Duration(milliseconds: 450);
  static const quick = Duration(milliseconds: 250);

  /// Finishes a movement that the finger started.
  static final spring =
      SpringDescription.withDampingRatio(mass: 1, stiffness: 300);

  static Duration of(BuildContext context, Duration duration) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
}

/// Avenir has no Cyrillic, so Inter completes it.
abstract final class UiText {
  static const family = 'Avenir';
  static const fallback = ['Inter'];

  static TextStyle style(double size,
          {bool bold = false,
          Color? color,
          double? height,
          double tracking = 0}) =>
      TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: size,
        height: height,
        color: color,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
        letterSpacing: tracking * size,
        leadingDistribution: TextLeadingDistribution.even,
      );

  static final title = style(33, bold: true, height: 1.12, tracking: -.03);
  static final sheetTitle = style(23, bold: true, height: 1.35, tracking: -.02);
  static final section = style(19, bold: true, height: 1.35, tracking: -.01);
  static final boxTitle = style(17, bold: true, height: 1.35);
  static final row = style(17, height: 1.25);
  static final body = style(16, height: 1.35);
  static final bodyBold = style(16, bold: true, height: 1.35);
  static final small = style(14, height: 1.3, color: UiColors.muted);
  static final action = style(17, bold: true, height: 1.35);
}

double uiTextWidth(String text, TextStyle style) {
  final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr)
    ..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

ThemeData uiTheme() {
  const scheme = ColorScheme.light(
    primary: Colors.black,
    onPrimary: Colors.white,
    secondary: UiColors.mint,
    onSecondary: Colors.black,
    surface: Colors.white,
    onSurface: Colors.black,
    error: UiColors.red,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: UiColors.base,
    fontFamily: UiText.family,
    fontFamilyFallback: UiText.fallback,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    textSelectionTheme: const TextSelectionThemeData(
      cursorColor: Colors.black,
      selectionColor: UiColors.deepLilac,
      selectionHandleColor: Colors.black,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: UiColors.page,
      hintStyle: UiText.row.copyWith(color: const Color(0xff757575)),
      errorStyle: UiText.style(15, color: UiColors.red),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 17),
      border: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        borderSide: BorderSide.none,
      ),
    ),
  );
}

/// A stored colour exactly as it was chosen. Draw it through [UiTone].
Color uiColor(String? stored) {
  final digits = stored?.replaceFirst(RegExp('^(#|0x)'), '');
  final value = digits == null ? null : int.tryParse(digits, radix: 16);
  if (value == null) return UiColors.lilac;
  return Color(digits!.length == 6 ? 0xff000000 | value : value);
}

/// A colour the way the database stores it.
String uiHex(Color color) =>
    '0x${color.toARGB32().toRadixString(16).padLeft(8, '0')}';
