import 'dart:math';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/reports/period.dart' show MonthStepper;
import 'package:cashew_selfhosted/ui/reports/reports.dart' show share;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/ui/transactions/filter.dart' show FilterChips;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

enum _Span { month, year, all }

/// An account as a page: its card and where its money went on the left, the
/// transactions of the same period on the right.
class WideAccount extends StatefulWidget {
  const WideAccount(this.walletPk, {super.key});

  final String walletPk;

  @override
  State<WideAccount> createState() => _WideAccountState();
}

class _WideAccountState extends State<WideAccount> {
  _Span _span = _Span.all;

  /// Only the transactions of this category are on the right.
  String? _category;

  @override
  void initState() {
    super.initState();
    shownMonth.addListener(_redraw);
  }

  @override
  void dispose() {
    shownMonth.removeListener(_redraw);
    super.dispose();
  }

  void _redraw() => setState(() {});

  void _choose(String pk) =>
      setState(() => _category = _category == pk ? null : pk);

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) => ledger.walletsByPk[widget.walletPk],
        onGone: () => UiGo.accounts(context),
        builder: _page,
      );

  Widget _page(BuildContext context, TransactionWallet account) {
    final ledger = Ledger.of(context), pk = account.walletPk;
    final live = !ledger.archivedWallets.contains(pk);
    final month = monthAt(shownMonth.value ?? monthIndex(ledger.now));
    bool inSpan(DateTime date) => switch (_span) {
          _Span.all => true,
          _Span.year => date.year == month.year,
          _Span.month => DateUtils.isSameMonth(date, month),
        };
    final here = [
      for (final t in ledger.recorded)
        if (t.walletFk == pk && inSpan(t.dateCreated)) t
    ];
    final spent = <String, double>{};
    for (final t in here) {
      if (!t.paid || t.income || ledger.isCorrection(t)) continue;
      spent[t.categoryFk] = (spent[t.categoryFk] ?? 0) - t.amount;
    }
    final parts = [
      for (final e in spent.entries)
        if (e.value >= .005) (ledger.categoriesByPk[e.key], e.value)
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final chosen =
        parts.any((p) => p.$1?.categoryPk == _category) ? _category : null;
    final shown = chosen == null
        ? here
        : [
            for (final t in here)
              if (t.categoryFk == chosen && !t.income) t
          ];
    final boxes = accountDays(context, account, shown);

    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) => WholeCard(account,
              balance: ledger.money(ledger.balanceOf(pk),
                  currency: account.currency),
              width: box.maxWidth),
        ),
        if (live && ledger.accounts.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: UiPress(
              radius: 26,
              onTap: () => UiGo.transferFrom(context, pk),
              child: Container(
                constraints: const BoxConstraints(minHeight: 52),
                decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(26)),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.arrow_forward_rounded, size: 24),
                    const SizedBox(width: 8),
                    Flexible(
                        child:
                            Text('ui-transfer'.tr(), style: UiText.bodyBold)),
                  ],
                ),
              ),
            ),
          ),
        UiBox(children: [
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (span, text) in const [
              (_Span.month, 'ui-month'),
              (_Span.year, 'ui-year'),
              (_Span.all, 'ui-all-time'),
            ])
              UiChip(text.tr(),
                  selected: _span == span,
                  onTap: () => setState(() => _span = span)),
          ]),
          if (_span != _Span.all)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: MonthStepper(year: _span == _Span.year),
            ),
          const SizedBox(height: 12),
          if (parts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 18),
              child: Text('ui-no-expenses-in'.tr(),
                  textAlign: TextAlign.center,
                  style: UiText.body.copyWith(color: const Color(0xff555555))),
            )
          else ...[
            Center(
              child: SpendingRing(
                parts,
                currency: account.currency,
                chosen: chosen,
                onChoose: _choose,
              ),
            ),
            const SizedBox(height: 8),
            for (final (category, sum) in parts)
              DecoratedBox(
                  key: ValueKey(category?.categoryPk),
                  decoration: BoxDecoration(
                      color: chosen != null && category?.categoryPk == chosen
                          ? UiColors.page
                          : Colors.white,
                      borderRadius: BorderRadius.circular(23)),
                  child: UiRow(
                    leading: CategoryDisc(category),
                    title: category?.name ?? '',
                    subtitle:
                        share(sum, parts.fold(0.0, (all, p) => all + p.$2)),
                    trailing: Text(
                        ledger.money(sum, currency: account.currency),
                        style: UiText.bodyBold),
                    onTap: category == null
                        ? null
                        : () => _choose(category.categoryPk),
                  )),
          ],
        ]),
      ],
    );
    final chips = [
      if (chosen != null)
        (
          ledger.categoriesByPk[chosen]?.name ?? '',
          () => setState(() => _category = null)
        ),
    ];

    return LayoutBuilder(builder: (context, box) {
      final padding = UiPage.padding;
      final both = box.maxWidth >= 640;
      final side = both
          ? (box.maxWidth * .42).clamp(300.0, 436.0)
          : box.maxWidth - padding.horizontal;
      return CustomScrollView(
        key: const PageStorageKey('account'),
        slivers: [
          SliverPadding(
            padding: padding.copyWith(bottom: 0),
            sliver: SliverToBoxAdapter(child: UiPageHead(account.name)),
          ),
          SliverPadding(
            padding: padding.copyWith(top: 0),
            sliver: both
                ? SliverCrossAxisGroup(slivers: [
                    SliverConstrainedCrossAxis(
                        maxExtent: side,
                        sliver: SliverToBoxAdapter(child: left)),
                    SliverCrossAxisExpanded(
                        flex: 1, sliver: _days(chips, boxes)),
                  ])
                : SliverMainAxisGroup(slivers: [
                    SliverToBoxAdapter(child: left),
                    _days(chips, boxes),
                  ]),
          ),
        ],
      );
    });
  }

  Widget _days(List<(String, VoidCallback)> chips, List<Widget> boxes) =>
      SliverList.builder(
        itemCount: boxes.length + 1,
        itemBuilder: (context, i) => i > 0
            ? boxes[i - 1]
            : boxes.isEmpty
                ? UiNothing('ui-not-found'.tr())
                : FilterChips(chips),
      );
}

/// The spending of a period as a ring. A tap on a part picks its category.
class SpendingRing extends StatelessWidget {
  const SpendingRing(this.parts,
      {super.key,
      required this.currency,
      required this.chosen,
      required this.onChoose});

  final List<(TransactionCategory?, double)> parts;
  final String? currency, chosen;
  final ValueChanged<String> onChoose;

  static const size = 240.0, _radius = 82.0, _stroke = 42.0;

  double get _all => parts.fold(0.0, (sum, p) => sum + p.$2);

  void _tap(Offset at) {
    final d = at - const Offset(size / 2, size / 2);
    if ((d.distance - _radius).abs() > _stroke / 2 + 4) return;
    // Clockwise from the top, like the parts.
    var turn = (atan2(d.dy, d.dx) + pi / 2) / (2 * pi) % 1;
    for (final (category, sum) in parts) {
      turn -= sum / _all;
      if (turn > 0) continue;
      if (category != null) onChoose(category.categoryPk);
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), all = _all;
    final now = parts.where((p) => p.$1?.categoryPk == chosen).firstOrNull;
    final one = chosen == null ? null : now;
    final pictures = <Widget>[];
    var from = 0.0;
    for (final (category, sum) in parts) {
      final part = sum / all, angle = (from + part / 2) * 2 * pi - pi / 2;
      from += part;
      if (part < .07) continue;
      pictures.add(Positioned(
        left: size / 2 + _radius * cos(angle) - 13,
        top: size / 2 + _radius * sin(angle) - 13,
        child: Opacity(
          opacity: one == null || category == one.$1 ? 1 : .3,
          child: UiPicture(
              asset: category?.iconName,
              emoji: category?.emojiIconName,
              size: 26),
        ),
      ));
    }
    return Semantics(
      label: '${'ui-spent'.tr()} ${ledger.money(all, currency: currency)}',
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTapUp: (d) => _tap(d.localPosition),
          child: SizedBox.square(
            dimension: size,
            child: CustomPaint(
              painter: _RingPainter([
                for (final (category, sum) in parts)
                  (
                    ledger.toneOf(category).color.withValues(
                        alpha: one == null || category == one.$1 ? 1 : .3),
                    sum / all
                  )
              ]),
              child: Stack(children: [
                ...pictures,
                Center(
                  child: SizedBox(
                    width: 112,
                    child: MediaQuery.withNoTextScaling(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                              ledger.money(one?.$2 ?? all, currency: currency),
                              style: UiText.style(30,
                                  bold: true, height: 1.2, tracking: -.03)),
                        ),
                        Text(one?.$1?.name ?? 'ui-spent'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.style(14,
                                color: const Color(0xff555555))),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.parts);

  final List<(Color, double)> parts;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Rect.fromCircle(center: size.center(Offset.zero), radius: 82);
    final gap = parts.length > 1 ? .009 : 0.0;
    var from = 0.0;
    for (final (color, part) in parts) {
      canvas.drawArc(
          ring,
          (from + gap / 2) * 2 * pi - pi / 2,
          max(.004, part - gap) * 2 * pi,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 42
            ..color = color);
      from += part;
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => true;
}
