import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/accounts/account_actions.dart';
import 'package:cashew_selfhosted/ui/accounts/main_account.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// One account: its card, which shrinks into a header, and everything that ever
/// happened on it.
class AccountPage extends StatelessWidget {
  const AccountPage(this.walletPk, {super.key});

  final String walletPk;

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) => ledger.walletsByPk[walletPk],
        builder: (context, account) => _page(context, account),
      );

  Widget _page(BuildContext context, TransactionWallet account) {
    final ledger = Ledger.of(context);
    final live = !ledger.archivedWallets.contains(walletPk);
    final boxes = accountDays(
        context, account, ledger.recorded.where((t) => t.walletFk == walletPk));
    return UiLayer(
      fills: true,
      dock: live && ledger.accounts.length > 1
          ? TransferSlider(
              onTransfer: () => UiGo.transferFrom(context, walletPk))
          : null,
      child: LayoutBuilder(
        builder: (context, box) => Stack(children: [
          CustomScrollView(slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _CardHeader.of(
                context,
                account,
                balance: ledger.money(ledger.balanceOf(walletPk),
                    currency: account.currency),
                width: min(box.maxWidth, 480),
              ),
            ),
            if (boxes.isEmpty)
              SliverToBoxAdapter(child: UiNothing('ui-no-transactions'.tr()))
            else
              SliverList.builder(
                itemCount: boxes.length,
                itemBuilder: (context, i) => boxes[i],
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 84)),
          ]),
          if (live)
            Positioned(
              right: UiShape.plusInset,
              bottom: UiShape.plusInset,
              child: UiPlus(
                label: 'add-transaction'.tr(),
                onTap: () => UiGo.newTransaction(context, account: walletPk),
                onLongPress: () => UiGo.addMenu(context),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The days of one account, in its currency. Under a title stands where the
/// money went, not the account again.
List<Widget> accountDays(BuildContext context, TransactionWallet account,
    Iterable<Transaction> transactions) {
  final ledger = Ledger.of(context);
  return dayBoxes(
    context,
    transactions,
    onTap: (t) => UiGo.transaction(context, t),
    currency: account.currency,
    detail: (t) {
      final pair = ledger.pairOf(t);
      if (pair != null) {
        final other = ledger.walletsByPk[pair.walletFk]?.name ?? '';
        return t.amount < 0 ? '→ $other' : '← $other';
      }
      if (ledger.loanOf(t) case final loan?) {
        return '${ledger.loanWord(t)}, ${lowerFirst(loan.name)}';
      }
      final category = ledger.categoryOf(t)?.name ?? '';
      return category == ledger.titleOf(t) ? '' : category;
    },
  );
}

/// The card as it stands at the top of an account, whole.
class WholeCard extends StatelessWidget {
  const WholeCard(this.account,
      {super.key, required this.balance, required this.width});

  final TransactionWallet account;
  final String balance;
  final double width;

  @override
  Widget build(BuildContext context) {
    final header =
        _CardHeader.of(context, account, balance: balance, width: width);
    return SizedBox(
        height: header.maxExtent, child: header.build(context, 0, false));
  }
}

class _CardHeader extends SliverPersistentHeaderDelegate {
  const _CardHeader(this.account,
      {required this.balance, required this.height, required this.star});

  factory _CardHeader.of(BuildContext context, TransactionWallet account,
      {required String balance, required double width}) {
    final ledger = Ledger.of(context);
    return _CardHeader(
      account,
      balance: balance,
      height: (width - 16) / UiShape.cardRatio,
      star: ledger.archivedWallets.contains(account.walletPk)
          ? null
          : account.walletPk == ledger.mainWalletPk,
    );
  }

  static const low = 68.0, gap = 8.0;

  final TransactionWallet account;
  final String balance;
  final double height;

  /// Filled, empty, or none at all for an archived account.
  final bool? star;

  @override
  double get maxExtent => height + gap * 2;
  @override
  double get minExtent => low + gap * 2;

  @override
  bool shouldRebuild(_CardHeader old) =>
      old.account != account ||
      old.balance != balance ||
      old.height != height ||
      old.star != star;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    final shrunk = shrinkOffset.clamp(0.0, height - low);
    final c = shrunk / (height - low);
    double mix(double a, double b) => lerpDouble(a, b, c)!;
    double gone(double speed) => (1 - c * speed).clamp(0.0, 1.0);
    final tone = Ledger.of(context).accountTone(account);
    return ColoredBox(
      color: UiColors.page,
      child: Padding(
        padding: const EdgeInsets.all(gap),
        // The card keeps the shape of a bank card, so its type keeps its size.
        child: MediaQuery.withNoTextScaling(
          child: CustomPaint(
            painter: RayPainter(tone, strength: gone(1.4)),
            child: LayoutBuilder(builder: (context, box) {
              final sum = UiText.style(62,
                  bold: true, height: 1.1, tracking: -.04, color: tone.ink);
              final painter = TextPainter(
                  text: TextSpan(text: balance, style: sum),
                  textDirection: TextDirection.ltr)
                ..layout();
              final big = min(1.0, (box.maxWidth - 84) / painter.width);
              final small = min(25 / 62, (box.maxWidth - 110) / painter.width);
              painter.dispose();
              return Stack(children: [
                Positioned(
                  left: mix(20, 24),
                  top: mix(16, 9),
                  child: UiPress(
                    label: '${'ui-balance'.tr()}: $balance',
                    onTap: () => fixBalance(context, account),
                    child: Text(balance,
                        softWrap: false,
                        style: sum.copyWith(
                            fontSize: 62 * mix(big, small),
                            letterSpacing: -2.5 * mix(big, small))),
                  ),
                ),
                Positioned(
                  left: mix(20, 24),
                  right: 92,
                  top: mix(88, 38),
                  child: Text(account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: UiText.style(mix(16, 14),
                          height: 1.25, color: tone.ink)),
                ),
                Positioned(
                  right: 8,
                  bottom: mix(6, 3),
                  child: UiPress(
                    label: 'ui-edit-account'.tr(),
                    onTap: () => UiGo.editAccount(context, account),
                    child: SizedBox.square(
                      dimension: mix(76, 62),
                      child: Center(
                          child: UiPicture(
                              asset: account.iconName, size: mix(58, 42))),
                    ),
                  ),
                ),
                if (star != null && c < .33)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Opacity(opacity: gone(3), child: _star(context)),
                  ),
              ]);
            }),
          ),
        ),
      ),
    );
  }

  Widget _star(BuildContext context) {
    final ink = Ledger.of(context).accountTone(account).ink;
    final pinned = appStateSettings['mainWalletPlace'] != null;
    final icon = SizedBox.square(
      dimension: 48,
      child: Icon(star! ? Icons.star_rounded : Icons.star_outline_rounded,
          size: 26, color: ink),
    );
    final label = (!star!
            ? 'ui-make-main'
            : pinned
                ? 'ui-unpin'
                : 'ui-main-account')
        .tr();
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: star! && !pinned
          ? Semantics(label: label, child: icon)
          : UiPress(
              label: label,
              radius: 24,
              onTap: () =>
                  star! ? unpinAccount(context) : pinAccount(context, account),
              child: icon,
            ),
    );
  }
}

/// The way from an account to a transfer. The thumb travels to where "Transfer"
/// stands in the switch of the next screen and turns into that word.
class TransferSlider extends StatefulWidget {
  const TransferSlider({super.key, required this.onTransfer});

  /// Completes when the transfer is closed; then the thumb goes back.
  final Future<void> Function() onTransfer;

  @override
  State<TransferSlider> createState() => _TransferSliderState();
}

class _TransferSliderState extends State<TransferSlider>
    with SingleTickerProviderStateMixin {
  late final _at = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 350));
  bool _busy = false;

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_busy) return;
    _busy = true;
    final still = MediaQuery.disableAnimationsOf(context);
    still ? _at.value = 1 : await _at.animateTo(1, curve: Curves.easeOutCubic);
    if (!mounted) return;
    await widget.onTransfer();
    if (!mounted) return;
    still
        ? _at.value = 0
        : await _at.animateBack(0, curve: Curves.easeOutCubic);
    _busy = false;
  }

  void _end(DragEndDetails details) {
    if (_busy) return;
    final speed = details.primaryVelocity ?? 0;
    speed > 500 || _at.value > .45 && speed > -500
        ? _go()
        : _at.animateBack(0, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final step = (box.maxWidth - 10) / 3, way = step * 2;
        return GestureDetector(
          onHorizontalDragUpdate: (d) {
            if (!_busy) _at.value += d.delta.dx / way;
          },
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: () {
            if (!_busy && _at.value > 0) _at.animateBack(0);
          },
          child: MediaQuery.withNoTextScaling(
            child: AnimatedBuilder(
              animation: _at,
              builder: (context, _) => _draw(step, way),
            ),
          ),
        );
      });

  Widget _draw(double step, double way) {
    final p = _at.value;
    double mix(double a, double b) => lerpDouble(a, b, p)!;
    Widget seen(double opacity, Widget child) =>
        Opacity(opacity: opacity.clamp(0, 1), child: child);
    Widget word(String text, {bool bold = false, Color? color}) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text.tr(),
                style: UiText.style(16,
                    bold: bold, color: color ?? const Color(0xffc4c4c4))),
          ),
        );
    return Container(
      height: mix(44, UiShape.actionHeight),
      decoration: BoxDecoration(
          color: UiColors.onBase, borderRadius: BorderRadius.circular(33)),
      child: Stack(children: [
        for (final (i, name) in ['ui-expense', 'ui-income-one'].indexed)
          Positioned(
            left: 5 + step * i,
            width: step,
            top: 0,
            bottom: 0,
            child: ExcludeSemantics(child: seen(p * 2.5 - 1.5, word(name))),
          ),
        Positioned(
          left: 76,
          right: 16,
          top: 0,
          bottom: 0,
          child: ExcludeSemantics(
            child: seen(
              1 - p * 4,
              Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('ui-slide-transfer'.tr(),
                      style: UiText.style(14, color: const Color(0xff9a9a9a))),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: mix(6, 5 + way),
          width: mix(64, step),
          top: mix(6, 5),
          bottom: mix(6, 5),
          child: UiPress(
            label: 'ui-between-accounts'.tr(),
            radius: 28,
            onTap: _go,
            child: DecoratedBox(
              decoration: BoxDecoration(
                  color: UiColors.lilac,
                  borderRadius: BorderRadius.circular(28)),
              child: Stack(fit: StackFit.expand, children: [
                seen(
                    2.8 - p * 5,
                    const Icon(Icons.arrow_forward_rounded,
                        size: 24, color: Colors.black)),
                seen(p * 5 - 2.6,
                    word('ui-transfer', bold: true, color: Colors.black)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
