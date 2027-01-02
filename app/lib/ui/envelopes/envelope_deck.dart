import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/home/deck.dart' show deckTarget;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;

/// Envelopes as a deck that is leafed through sideways. The open one is on the
/// left and on top; the next ones show their right edge from under it.
///
/// One number, [_place], drives everything: the finger moves it, a spring
/// finishes.
class EnvelopeDeck extends StatefulWidget {
  const EnvelopeDeck(this.categories, this.month,
      {super.key, required this.income});

  final List<TransactionCategory> categories;
  final DateTime month;
  final bool income;

  static const height = 270.0;

  /// The open card of each deck stays open in the next month.
  static final places = {false: 0, true: 0};

  @override
  State<EnvelopeDeck> createState() => _EnvelopeDeckState();
}

class _EnvelopeDeckState extends State<EnvelopeDeck>
    with SingleTickerProviderStateMixin {
  static const peek = 62.0, edge = 7.0, gap = 8.0, side = 8.0, air = 12.0;
  static const thin = 3;

  late final _place = AnimationController.unbounded(
      vsync: this,
      value: min(EnvelopeDeck.places[widget.income]!.toDouble(), _max));
  double _from = 0, _step = 1;

  int get _last => widget.categories.length - 1;
  double get _max => max(0, _last).toDouble();
  double get _f => _place.value.clamp(0, _max);

  @override
  void didUpdateWidget(EnvelopeDeck old) {
    super.didUpdateWidget(old);
    if (_place.value > _max) _place.value = _max;
  }

  @override
  void dispose() {
    _place.dispose();
    super.dispose();
  }

  void _snap(double target, [double velocity = 0]) {
    final to = target.roundToDouble().clamp(0.0, _max);
    EnvelopeDeck.places[widget.income] = to.round();
    if (MediaQuery.disableAnimationsOf(context)) {
      _place.value = to;
    } else {
      _place.animateWith(
          SpringSimulation(UiMotion.spring, _f, to, velocity, snapToEnd: true));
    }
  }

  void _dragEnd(DragEndDetails details) {
    final speed = -(details.primaryVelocity ?? 0);
    _snap(deckTarget(_f, _from, speed), speed / _step);
  }

  static double _unit(double x) => x.clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final faces = [
      for (final c in widget.categories)
        _Face(ledger, c, Gauge(ledger, c, widget.month))
    ];
    return MediaQuery(
      // The deck moves almost at once and its geometry is fixed.
      data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.noScaling,
          gestureSettings: const DeviceGestureSettings(touchSlop: 8)),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onHorizontalDragDown: (_) => _place.stop(),
        onHorizontalDragStart: (_) => _from = _f,
        onHorizontalDragUpdate: (d) =>
            _place.value = (_f - d.delta.dx / _step).clamp(0, _max),
        onHorizontalDragEnd: _dragEnd,
        onHorizontalDragCancel: () {
          if (!_place.isAnimating && _f % 1 != 0) _snap(_f);
        },
        child: SizedBox(
          height: EnvelopeDeck.height + air * 2,
          child: LayoutBuilder(
            builder: (context, box) => AnimatedBuilder(
              animation: _place,
              builder: (context, _) => _cards(faces, box.maxWidth),
            ),
          ),
        ),
      ),
    );
  }

  Widget _cards(List<_Face> faces, double width) {
    final f = _f, n = _last;
    final card =
        width - side - gap - peek * min(2, n) - edge * (n - 2).clamp(0, thin);
    _step = card + gap;
    double near(int i) => _unit(f + 3 - i);
    final lefts = [side - f * _step];
    for (var i = 0; i < n; i++) {
      lefts.add(lefts[i] +
          lerpDouble(
              edge * _unit(f + 2 + thin - i) + (peek - edge) * near(i + 1),
              _step,
              _unit(f - i))!);
    }
    // At the end of the deck the cards lean on the right edge.
    final rest = max(0.0, width - side - card - lefts[n]);
    return Stack(clipBehavior: Clip.hardEdge, children: [
      for (var i = n; i >= 0; i--)
        if (i - f < thin + 3 &&
            lefts[i] + rest < width &&
            lefts[i] + rest + card > 0)
          Positioned(
            key: ValueKey(faces[i].category.categoryPk),
            left: lefts[i] + rest,
            top: air,
            width: card,
            height: EnvelopeDeck.height,
            child: _card(faces[i], i, card, 1 - _unit((f - i).abs()), near(i)),
          ),
    ]);
  }

  Widget _card(_Face face, int i, double width, double open, double visible) {
    final c = face.category;
    void plan() => UiGo.plan(context, c, widget.month);
    void details() => UiGo.envelope(context, c, widget.month);
    bool front() {
      if (_f.round() == i) return true;
      _snap(i.toDouble());
      return false;
    }

    return Semantics(
      button: true,
      label: '${c.name}. ${face.say}. ${face.sum}',
      excludeSemantics: true,
      onTap: details,
      customSemanticsActions: {
        CustomSemanticsAction(label: face.planAction): plan
      },
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => front() ? details() : null,
          child: _EnvelopeCard(face,
              width: width,
              open: open,
              visible: visible,
              onPlan: () => front() ? plan() : null),
        ),
      ),
    );
  }
}

/// What one card says, worked out once and not on every frame.
class _Face {
  _Face(Ledger ledger, this.category, this.gauge)
      : color = ledger.toneOf(category).color,
        say = gauge.say(ledger),
        planned = gauge.plan > 0,
        sum = gauge.plan > 0 ? ledger.money(gauge.plan) : 'ui-set-plan'.tr() {
    sumWidth = uiTextWidth(sum, sumStyle);
  }

  static final sumStyle =
      UiText.style(46, bold: true, height: 1, tracking: -.04);

  final TransactionCategory category;
  final Gauge gauge;
  final Color color;
  final String say, sum;
  final bool planned;
  late final double sumWidth;

  String get planAction => (planned ? 'ui-change-plan' : 'ui-set-plan').tr();
}

/// The card is its own scale: the colour shows how much is left. Everything
/// that matters keeps to the right side, which also shows from under the
/// others. [open] is 1 for the front card.
class _EnvelopeCard extends StatelessWidget {
  const _EnvelopeCard(this.face,
      {required this.width,
      required this.open,
      required this.visible,
      required this.onPlan});

  final _Face face;
  final double width, open, visible;
  final VoidCallback onPlan;

  @override
  Widget build(BuildContext context) {
    final t = open, gauge = face.gauge, c = face.category;
    double mix(double from, double to) => lerpDouble(from, to, t)!;
    final ink = gauge.ink;
    final late = (t * 2 - 1).clamp(0.0, 1.0);
    final pad = mix(10, 16);
    final scale = mix(min(.32, (_EnvelopeDeckState.peek - 16) / face.sumWidth),
        min(1, (width - 32) / face.sumWidth));
    final bottom = mix(13, 14), sumHeight = 46 * scale;
    final icon = 52 * mix(.65, 1);
    Widget scaled(double scale, Widget child) => Transform.scale(
        scale: scale, alignment: Alignment.topRight, child: child);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          gauge.glow == null
              ? const BoxShadow(
                  color: Color(0x1f000000), blurRadius: 8, offset: Offset(2, 0))
              : BoxShadow(color: gauge.glow!, blurRadius: 6),
        ],
      ),
      child: Stack(children: [
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: EnvelopeDeck.height * gauge.fill,
          child: ColoredBox(color: face.color),
        ),
        Positioned(
          left: 16,
          top: 20,
          width: max(0, width - 32 - 90),
          child: Opacity(
            opacity: late * (gauge.over ? 1 : .7),
            child: Text(face.say,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.style(15, height: 1.35, color: ink)),
          ),
        ),
        Positioned(
          right: pad,
          top: mix(14, 18),
          child: Opacity(
            opacity: face.planned ? visible : 1 - t,
            child: scaled(
              mix(.66, 1),
              Text(gauge.percent,
                  style: UiText.style(26,
                      bold: true, height: 1, tracking: -.02, color: ink)),
            ),
          ),
        ),
        Positioned(
          right: pad,
          bottom: bottom + sumHeight + mix(7, 30),
          child: Opacity(
            opacity: visible,
            child: UiPicture(
                asset: c.iconName, emoji: c.emojiIconName, size: icon),
          ),
        ),
        Positioned(
          right: pad,
          bottom: bottom + sumHeight + 2,
          width: width - 32,
          child: Opacity(
            opacity: late,
            child: Text(c.name,
                maxLines: 1,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                style: UiText.style(19, height: 24 / 19, color: ink)),
          ),
        ),
        Positioned(
          right: pad,
          top: EnvelopeDeck.height - bottom - sumHeight,
          child: Opacity(
            opacity: face.planned ? visible : t,
            child: scaled(
              scale,
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onPlan,
                child: Text(face.sum,
                    softWrap: false,
                    style: _Face.sumStyle.copyWith(color: ink)),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Every envelope at once, for wide pages. A card is the same scale as in the
/// deck.
class EnvelopeGrid extends StatelessWidget {
  const EnvelopeGrid(this.categories, this.month, {super.key});

  final List<TransactionCategory> categories;
  final DateTime month;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    return GridView.builder(
      shrinkWrap: true,
      primary: false,
      padding: EdgeInsets.zero,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisExtent: 212,
          mainAxisSpacing: 10,
          crossAxisSpacing: 10),
      itemCount: categories.length,
      itemBuilder: (context, i) => _tile(context, ledger, categories[i]),
    );
  }

  Widget _tile(BuildContext context, Ledger ledger, TransactionCategory c) {
    final face = _Face(ledger, c, Gauge(ledger, c, month));
    final gauge = face.gauge, ink = gauge.ink;
    Widget fit(Widget child) => FittedBox(fit: BoxFit.scaleDown, child: child);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: Container(
        key: ValueKey(c.categoryPk),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          boxShadow: [
            if (gauge.glow != null)
              BoxShadow(color: gauge.glow!, blurRadius: 6),
          ],
        ),
        child: Stack(fit: StackFit.expand, children: [
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionallySizedBox(
              heightFactor: gauge.fill.clamp(0, 1),
              widthFactor: 1,
              child: ColoredBox(color: face.color),
            ),
          ),
          UiPress(
            label: '${c.name}. ${face.say}',
            radius: 22,
            onTap: () => UiGo.envelope(context, c, month),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 14, 15, 52),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(gauge.percent,
                      style: UiText.style(24,
                          bold: true, height: 1.1, tracking: -.02, color: ink)),
                  fit(Text(face.say,
                      style: UiText.style(14,
                          height: 1.3,
                          color: ink.withValues(
                              alpha: gauge.over ? ink.a : ink.a * .7)))),
                  const Spacer(),
                  UiPicture(
                      asset: c.iconName, emoji: c.emojiIconName, size: 42),
                  const SizedBox(height: 6),
                  Text(c.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.style(16, height: 1.25, color: ink)),
                ],
              ),
            ),
          ),
          Positioned(
            left: 15,
            right: 15,
            bottom: 10,
            height: 42,
            child: Align(
              alignment: Alignment.centerRight,
              child: UiPress(
                label: '${face.planAction}. ${face.sum}',
                onTap: () => UiGo.plan(context, c, month),
                child: fit(Text(face.sum,
                    style: UiText.style(face.planned ? 31 : 19,
                        bold: true, height: 1.1, tracking: -.04, color: ink))),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
