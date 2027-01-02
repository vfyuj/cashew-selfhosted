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

  /// The five ready-made colours of an account or a category.
  static const swatches = [lilac, mint, peach, deepLilac, deepMint];
  static const accountSwatches = [dark, accountLilac, mint, peach, lilac];
}

/// A card colour with the two shades its rays are drawn in.
@immutable
class UiTone {
  const UiTone(this.color, this.ray, this.lightRay, [this.ink = Colors.black]);

  final Color color, ray, lightRay, ink;

  static const _known = {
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
  factory UiTone.parse(String? stored, [Color fallback = UiColors.lilac]) {
    final digits = stored?.replaceFirst(RegExp('^(#|0x)'), '');
    final value = digits == null ? null : int.tryParse(digits, radix: 16);
    if (value == null) return UiTone.of(fallback);
    return UiTone.of(Color(digits!.length == 6 ? 0xff000000 | value : value));
  }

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

/// A colour the way the database stores it.
String uiHex(Color color) =>
    '0x${color.toARGB32().toRadixString(16).padLeft(8, '0')}';
