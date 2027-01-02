import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/material.dart';

/// The two rays in the lower part of a card.
class RayPainter extends CustomPainter {
  const RayPainter(this.tone,
      {this.radius = UiShape.cardRadius, this.strength = 1});

  final UiTone tone;
  final double radius, strength;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.clipRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)));
    canvas.drawColor(tone.color, BlendMode.srcOver);
    final top = size.height * .38, h = size.height - top, w = size.width;
    void ray(double start, Color color) => canvas.drawPath(
        Path()
          ..moveTo(0, top + h * start)
          ..lineTo(w * .78, top + h * .62)
          ..lineTo(w * .34, top + h)
          ..lineTo(0, top + h)
          ..close(),
        Paint()..color = color.withValues(alpha: strength));
    if (strength > 0) {
      ray(.08, tone.ray);
      ray(.56, tone.lightRay);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(RayPainter old) =>
      old.tone != tone || old.radius != radius || old.strength != strength;
}

/// An envelope: a lighter flap folded over the top of the card.
class FlapPainter extends CustomPainter {
  const FlapPainter(this.tone,
      {this.radius = UiShape.cardRadius, this.flap = .58});

  final UiTone tone;
  final double radius;

  /// How far down the flap reaches, as a part of the height.
  final double flap;

  @override
  void paint(Canvas canvas, Size size) {
    final h = size.height * flap, w = size.width;
    canvas
      ..save()
      ..clipRRect(
          RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)))
      ..drawColor(tone.color, BlendMode.srcOver)
      ..drawPath(
          Path()
            ..lineTo(w, 0)
            ..lineTo(w, h * .62)
            ..lineTo(w * .84, h)
            ..close(),
          Paint()..color = tone.lightRay)
      ..restore();
  }

  @override
  bool shouldRepaint(FlapPainter old) =>
      old.tone != tone || old.radius != radius || old.flap != flap;
}

/// The big card of a transaction, a loan or an account page.
class RayCard extends StatelessWidget {
  const RayCard({
    super.key,
    required this.tone,
    required this.child,
    this.height,
    this.strength = .55,
    this.radius = UiShape.cardRadius,
    this.padding = const EdgeInsets.fromLTRB(18, 18, 18, 16),
  });

  final UiTone tone;
  final Widget child;

  /// Null keeps the proportions of a bank card as the minimum; the card grows
  /// when the system font is large.
  final double? height;
  final double strength, radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => CustomPaint(
          painter: RayPainter(tone, radius: radius, strength: strength),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: box.maxWidth,
              minHeight: height ??
                  // A wide column would make the card enormous.
                  (UiPlace.of(context) == UiPlace.page
                      ? 176
                      : box.maxWidth / UiShape.cardRatio),
            ),
            child: Padding(
              padding: padding,
              child: DefaultTextStyle.merge(
                style: UiText.body.copyWith(color: tone.ink),
                child: child,
              ),
            ),
          ),
        ),
      );
}

/// The white block that groups rows on a page or in a sheet.
class UiBox extends StatelessWidget {
  const UiBox({super.key, this.title, this.trailing, required this.children});

  final String? title, trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(UiShape.boxRadius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (title != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  Expanded(
                    child: Semantics(
                        header: true,
                        child: Text(title!, style: UiText.boxTitle)),
                  ),
                  if (trailing != null)
                    Text(trailing!,
                        style: UiText.style(15, color: UiColors.muted)),
                ]),
              ),
            ...children,
          ],
        ),
      );
}

/// A category, account or loan picture on its coloured circle.
class UiIconDisc extends StatelessWidget {
  const UiIconDisc({
    super.key,
    this.asset,
    this.emoji,
    this.icon,
    this.letter,
    this.color = UiColors.page,
    this.ink = Colors.black,
    this.size = 46,
  });

  /// A file name from assets/categories, as the database stores it.
  final String? asset, emoji, letter;
  final IconData? icon;
  final Color color, ink;
  final double size;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          child: icon != null
              ? Icon(icon, size: size * .52, color: ink)
              : letter != null
                  ? Text(letter!, style: UiText.style(size * .4, bold: true))
                  : UiPicture(asset: asset, emoji: emoji, size: size * .587),
        ),
      );
}

class UiPicture extends StatelessWidget {
  const UiPicture({super.key, this.asset, this.emoji, required this.size});

  final String? asset, emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (emoji != null && emoji!.isNotEmpty) {
      return SizedBox.square(
        dimension: size,
        child: FittedBox(
          child: MediaQuery.withNoTextScaling(
            child: Text(emoji!, style: const TextStyle(height: 1.15)),
          ),
        ),
      );
    }
    return Image.asset(
      'assets/categories/${asset ?? 'price-tag.png'}',
      width: size,
      height: size,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) =>
          Icon(Icons.sell_outlined, size: size * .85, color: Colors.black),
    );
  }
}

/// One line of a list: picture, name with a detail under it, and a value.
class UiRow extends StatelessWidget {
  const UiRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.toggled,
    this.enabled = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading, trailing;
  final VoidCallback? onTap, onLongPress;

  /// Not null turns the whole row into a switch.
  final bool? toggled;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final row = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 62),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(children: [
          if (leading != null) ...[leading!, const SizedBox(width: 13)],
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.row.copyWith(
                        color: enabled ? Colors.black : UiColors.faint)),
                if (subtitle != null && subtitle!.isNotEmpty)
                  Text(subtitle!, style: UiText.small),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            // The name matters more when large type leaves little room.
            MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.2, child: trailing!),
          ],
          if (toggled != null) ...[
            const SizedBox(width: 10),
            UiSwitch(toggled!),
          ],
        ]),
      ),
    );
    return onTap == null && onLongPress == null
        ? MergeSemantics(child: row)
        : UiPress(
            onTap: enabled ? onTap : null,
            onLongPress: onLongPress,
            toggled: toggled,
            child: row,
          );
  }
}

/// A thin progress line. [mark] is where today falls in the period.
class UiLine extends StatelessWidget {
  const UiLine(this.value,
      {super.key,
      this.color = Colors.black,
      this.track = const Color(0x24000000),
      this.mark});

  final double value;
  final double? mark;
  final Color color, track;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 7,
        child: LayoutBuilder(builder: (context, box) {
          final width = (box.maxWidth * value.clamp(0, 1)).toDouble();
          return Stack(clipBehavior: Clip.none, children: [
            Positioned.fill(child: _bar(track)),
            if (value > 0)
              Positioned(
                  left: 0,
                  top: 0,
                  bottom: 0,
                  width: width < 7 ? 7 : width,
                  child: _bar(color)),
            if (mark != null)
              Positioned(
                  left: box.maxWidth * mark!,
                  top: -5,
                  bottom: -5,
                  width: 2,
                  child: _bar(color)),
          ]);
        }),
      );

  Widget _bar(Color color) => DecoratedBox(
        decoration:
            BoxDecoration(color: color, borderRadius: BorderRadius.circular(5)),
      );
}

/// A quiet line over or under a large figure.
class UiCaption extends StatelessWidget {
  const UiCaption(this.text, {super.key, this.color = Colors.black});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(text,
      style:
          UiText.style(16, height: 1.35, color: color.withValues(alpha: .8)));
}

/// Two words over a thin scale: how much, and of what.
class ScaleText extends StatelessWidget {
  const ScaleText(this.left, this.right,
      {super.key,
      required this.value,
      this.color = Colors.black,
      this.track = const Color(0x24000000),
      this.mark});

  final String left, right;
  final double value;
  final double? mark;
  final Color color, track;

  @override
  Widget build(BuildContext context) {
    final style = UiText.style(15, height: 1.35, color: color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          children: [
            Text(left, style: style),
            if (right.isNotEmpty) Text(right, style: style),
          ],
        ),
        const SizedBox(height: 9),
        UiLine(value, color: color, track: track, mark: mark),
      ],
    );
  }
}
