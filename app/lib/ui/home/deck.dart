import 'dart:async';
import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

/// The home page's scroll view with the deck of account cards in it.
///
/// One number, [_open], drives the whole deck: 0 is folded, 1 is the second
/// card unfolded, and so on. The finger moves it, then a spring finishes. While
/// the deck is unfolded the page does not scroll; only the deck does.
class DeckScroll extends StatefulWidget {
  const DeckScroll({
    super.key,
    required this.size,
    required this.top,
    required this.header,
    required this.headerHeight,
    required this.accounts,
    required this.onAccount,
    required this.onArrange,
    required this.below,
  });

  /// The visible page, without the bottom bar.
  final Size size;
  final double top, headerHeight;
  final Widget header, below;
  final List<TransactionWallet> accounts;
  final ValueChanged<TransactionWallet> onAccount;
  final VoidCallback onArrange;

  @override
  State<DeckScroll> createState() => _DeckScrollState();
}

class _DeckScrollState extends State<DeckScroll>
    with SingleTickerProviderStateMixin {
  static const peek = 42.0, edge = 7.0, gap = 8.0, side = 8.0, air = 24.0;

  late final _open = AnimationController.unbounded(vsync: this, value: 0)
    ..addListener(_lockScroll);
  final _scroll = ScrollController();
  bool _locked = false;
  double _from = 0;
  Timer? _wheelEnd;

  int get _last => widget.accounts.length - 1;
  double get _max => max(0, _last).toDouble();
  double get _f => _open.value.clamp(0, _max);
  double get _cardHeight =>
      (widget.size.width - side * 2) / UiShape.cardRatio;
  double get _step => _cardHeight + gap - peek;

  @override
  void didUpdateWidget(DeckScroll old) {
    super.didUpdateWidget(old);
    if (_open.value > _max) _open.value = _max;
  }

  @override
  void dispose() {
    _wheelEnd?.cancel();
    _open.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _lockScroll() {
    if (_locked != _f > 0) setState(() => _locked = !_locked);
  }

  void _snap(double target, [double velocity = 0]) {
    final to = target.roundToDouble().clamp(0.0, _max);
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = to;
    } else {
      _open.animateWith(SpringSimulation(UiMotion.spring, _f, to, velocity,
          snapToEnd: true));
    }
  }

  /// Down: first the scrolled page comes back, then the cards unfold. Up is the
  /// other way round.
  void _pull(double dy) {
    final top = _scroll.offset;
    if (dy > 0 && top > 0) {
      final used = min(dy, top);
      _scroll.jumpTo(top - used);
      dy -= used;
    }
    final next = _f + dy / _step;
    if (next < 0) {
      _scroll.jumpTo(min(
          _scroll.offset - next * _step, _scroll.position.maxScrollExtent));
    }
    _open.value = next.clamp(0, _max);
  }

  void _dragStart(DragStartDetails _) {
    _open.stop();
    _from = _f;
  }

  void _dragEnd(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0, v = speed / 1000, f = _f;
    if (f == 0) {
      // The deck is folded and the finger was scrolling: pass the fling on.
      final position = _scroll.position;
      if (position.pixels > 0 && position is ScrollPositionWithSingleContext) {
        position.goBallistic(-speed);
      }
      return;
    }
    final moved = f - _from;
    final target = v.abs() > .35
        ? (v > 0
            ? (f + min(1.5, v * .5) - .5).ceilToDouble()
            : (f + max(-1.5, v * .5) + .5).floorToDouble())
        : f + (moved.abs() > .2 ? moved.sign * .3 : 0);
    _snap(target, speed / _step);
  }

  void _dragCancel() {
    if (!_open.isAnimating && _f % 1 != 0) _snap(_f);
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _open.stop();
      _pull(-event.scrollDelta.dy * .6);
      _wheelEnd?.cancel();
      _wheelEnd = Timer(const Duration(milliseconds: 110), () => _snap(_f));
    });
  }

  @override
  Widget build(BuildContext context) => MediaQuery(
        // The deck moves almost at once, not after the usual 18 points.
        data: MediaQuery.of(context).copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 8)),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onVerticalDragStart: _locked ? _dragStart : null,
          onVerticalDragUpdate: _locked ? (d) => _pull(d.delta.dy) : null,
          onVerticalDragEnd: _locked ? _dragEnd : null,
          child: SingleChildScrollView(
            controller: _scroll,
            physics: _locked
                ? const NeverScrollableScrollPhysics()
                : const ClampingScrollPhysics(),
            padding: EdgeInsets.only(top: widget.top, bottom: 84),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(height: widget.headerHeight, child: widget.header),
                Listener(
                  onPointerSignal: _wheel,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onVerticalDragDown: (_) => _open.stop(),
                    onVerticalDragStart: _dragStart,
                    onVerticalDragUpdate: (d) => _pull(d.delta.dy),
                    onVerticalDragEnd: _dragEnd,
                    onVerticalDragCancel: _dragCancel,
                    child: AnimatedBuilder(
                      animation: _open,
                      builder: (context, _) =>
                          _deck(widget.top + widget.headerHeight),
                    ),
                  ),
                ),
                RepaintBoundary(child: widget.below),
              ],
            ),
          ),
        ),
      );

  static double _unit(double x) => x.clamp(0.0, 1.0);
  static double _opened(int i, double f) => i == 0 ? 1 : _unit(f - i + 1);

  /// How much of the white "arrange accounts" card shows above the top card.
  double _end(double f) => _last > 0 ? _unit(f - _last + 1) : 1;

  /// The top edges of the cards. The primary one, number zero, lies lowest.
  List<double> _tops(double f) {
    final tops = List.filled(widget.accounts.length, 0.0);
    var y = peek * _end(f);
    for (var i = _last; i >= 0; i--) {
      tops[i] = y;
      if (i > 0) {
        final folded =
            edge * _unit(f + 5 - i) + (peek - edge) * _unit(f + 3 - i);
        y += lerpDouble(folded, _cardHeight + gap, _opened(i, f))!;
      }
    }
    return tops;
  }

  Widget _deck(double deckTop) {
    final f = _f, width = widget.size.width, height = _cardHeight;
    if (_last < 0) {
      return SizedBox(
          height: peek + air,
          child: Stack(children: [_arrange(width, height, 1)]));
    }
    final tops = _tops(f);
    // What is below travels with the lowest card and leaves the screen as soon
    // as one card has unfolded.
    final push = max(0.0,
            widget.size.height - deckTop - (_tops(1)[0] + height + air)) *
        _unit(f);

    return SizedBox(
      height: tops[0] + height + air + push,
      child: Stack(
        children: [
          if (_end(f) > 0) _arrange(width, height, _end(f)),
          for (var i = _last; i >= 0; i--)
            Positioned(
              key: ValueKey(widget.accounts[i].walletPk),
              top: tops[i],
              left: side + (i - f).clamp(0, 5) * 7,
              width: width - (side + (i - f).clamp(0, 5) * 7) * 2,
              height: height,
              child: _card(i, f),
            ),
        ],
      ),
    );
  }

  Widget _card(int i, double f) {
    final account = widget.accounts[i];
    final ledger = Ledger.of(context);
    final balance = ledger.money(ledger.balanceOf(account.walletPk),
        currency: account.currency);
    void tap() => i > _f ? _snap(i.toDouble()) : widget.onAccount(account);
    return Semantics(
      button: true,
      label: '${account.name}, $balance',
      onTap: () => widget.onAccount(account),
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: tap,
          child: AccountCard(account, balance,
              opened: _opened(i, f), visible: _unit(f + 3 - i)),
        ),
      ),
    );
  }

  Widget _arrange(double width, double height, double end) => Positioned(
        top: 0,
        left: side + 7,
        width: width - side * 2 - 14,
        height: height,
        child: Semantics(
          button: true,
          child: GestureDetector(
            onTap: widget.onArrange,
            child: Container(
              padding: const EdgeInsets.fromLTRB(20, 13, 20, 0),
              alignment: Alignment.topLeft,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(UiShape.accountRadius),
              ),
              child: MediaQuery.withNoTextScaling(
                child: Text('ui-set-up-accounts'.tr(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.style(16, height: 1)),
              ),
            ),
          ),
        ),
      );
}

/// A bank card. [opened] moves the balance from the thin edge to its big place
/// and the name under it; [visible] fades both on the far edges. Its geometry
/// is fixed, so the system font size does not apply inside.
class AccountCard extends StatelessWidget {
  const AccountCard(this.account, this.balance,
      {super.key, this.opened = 1, this.visible = 1});

  final TransactionWallet account;
  final String balance;
  final double opened, visible;

  static double _width(String text, TextStyle style) {
    final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr)
      ..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final tone = UiTone.parse(account.colour), t = opened;
    double mix(double from, double to, [double? k]) =>
        lerpDouble(from, to, k ?? t)!;
    final name = UiText.style(16, color: tone.ink, height: 1);
    final sum = UiText.style(48,
        bold: true, color: tone.ink, height: 1, tracking: -.035);
    final across = ((t - .2) / .8).clamp(0.0, 1.0);

    return MediaQuery.withNoTextScaling(
      child: CustomPaint(
        painter: RayPainter(tone, radius: UiShape.accountRadius),
        child: LayoutBuilder(builder: (context, box) {
          final room = box.maxWidth;
          final sumWidth = _width(balance, sum);
          // A long balance shrinks instead of leaving the card, and a long
          // name gives way to it.
          final big = min(1.0, (room - 48) / sumWidth);
          final small = min(.375, (room - 40) * .6 / sumWidth);
          final nameRoom = mix(
              max(40, room - 52 - sumWidth * small), room - 110, across);
          final nameWidth = min(_width(account.name, name) + 1, nameRoom);
          Widget faded(Widget child) => visible >= 1
              ? child
              : Opacity(opacity: visible.clamp(0, 1), child: child);
          return Stack(children: [
            Positioned(
              right: 20,
              bottom: 18,
              child: UiPicture(asset: account.iconName, size: 58),
            ),
            if (visible > 0) ...[
              Positioned(
                left: mix(20, 24),
                top: mix(13, 26),
                child: Transform.scale(
                  scale: mix(small, big),
                  alignment: Alignment.topLeft,
                  child: faded(Text(balance, softWrap: false, style: sum)),
                ),
              ),
              Positioned(
                left: mix(room - 20 - nameWidth, 24,
                    across * across * (3 - 2 * across)),
                top: mix(14, 84),
                width: nameWidth,
                child: faded(Text(account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: name)),
              ),
            ],
          ]);
        }),
      ),
    );
  }
}
