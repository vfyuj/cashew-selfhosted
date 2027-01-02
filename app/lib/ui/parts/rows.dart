import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// What a transaction moved and, when its account is in another currency, about
/// how much that is in the primary one.
class TransactionSum extends StatelessWidget {
  const TransactionSum(this.transaction,
      {super.key, this.signed = true, this.inMain = true});

  final Transaction transaction;
  final bool signed;

  /// Off where everything stands in the currency of one account.
  final bool inMain;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), t = transaction;
    final currency = ledger.currencyOf(t.walletFk);
    final sum = Text(
        ledger.money(signed ? t.amount : t.amount.abs(),
            currency: currency, plus: signed),
        style: UiText.bodyBold);
    final about = inMain ? ledger.inMainText(t.amount, currency) : null;
    return about == null
        ? sum
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [sum, Text(about, style: UiText.small)],
          );
  }
}

/// The same sum in the primary currency, under a large figure on a card.
class InMain extends StatelessWidget {
  const InMain(this.amount, this.currency, {super.key});

  final double amount;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final about = Ledger.of(context).inMainText(amount, currency);
    return about == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 8), child: UiCaption(about));
  }
}

/// The picture of what a transaction was for.
class TransactionDisc extends StatelessWidget {
  const TransactionDisc(this.transaction, {super.key, this.size = 46});

  final Transaction transaction;
  final double size;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), t = transaction;
    if (ledger.isPlainTransfer(t)) {
      return UiIconDisc(
          icon: Icons.swap_vert_rounded, color: UiColors.lilac, size: size);
    }
    final category = ledger.subcategoryOf(t) ?? ledger.categoryOf(t);
    return CategoryDisc(category, size: size);
  }
}

class CategoryDisc extends StatelessWidget {
  const CategoryDisc(this.category, {super.key, this.size = 46, this.color});

  final TransactionCategory? category;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => UiIconDisc(
        asset: category?.iconName,
        emoji: category?.emojiIconName,
        color: color ?? Ledger.of(context).toneOf(category).color,
        size: size,
      );
}

/// One transaction in a list.
class TransactionRow extends StatelessWidget {
  const TransactionRow(
    this.transaction, {
    super.key,
    this.detail,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.fresh = false,
    this.inMain = true,
  });

  final Transaction transaction;

  /// Replaces "day, account" under the name.
  final String? detail;
  final VoidCallback? onTap, onLongPress;
  final bool selected;

  /// Just saved: the row glows for a moment.
  final bool fresh;

  /// See [TransactionSum.inMain].
  final bool inMain;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), t = transaction;
    final account = ledger.walletsByPk[t.walletFk]?.name ?? '';
    Widget row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(children: [
        selected
            ? const UiIconDisc(
                icon: Icons.check_rounded,
                color: Colors.black,
                ink: Colors.white)
            : TransactionDisc(t),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text.rich(
                  TextSpan(children: [
                    TextSpan(text: ledger.titleOf(t)),
                    if (ledger.attachments[t.transactionPk]?.isNotEmpty ??
                        false)
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 5),
                          child: Icon(Icons.attach_file_rounded,
                              size: 16,
                              color: UiColors.faint,
                              semanticLabel: 'ui-has-attachment'.tr()),
                        ),
                      ),
                  ]),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.body.copyWith(height: 1.3)),
              Text(
                  detail ??
                      '${ledger.dayOf(t.dateCreated)}, ${lowerFirst(account)}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.small),
            ],
          ),
        ),
        const SizedBox(width: 10),
        TransactionSum(t, inMain: inMain),
      ]),
    );
    if (fresh && !MediaQuery.disableAnimationsOf(context)) {
      row = TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 1600),
        curve: const Interval(.4, 1, curve: Curves.easeOut),
        builder: (context, glow, child) => DecoratedBox(
          decoration: BoxDecoration(
            color: UiColors.mint.withValues(alpha: glow),
            borderRadius: BorderRadius.circular(16),
          ),
          child: child,
        ),
        child: row,
      );
    }
    return onTap == null && onLongPress == null
        ? MergeSemantics(child: row)
        : UiPress(
            onTap: onTap,
            onLongPress: onLongPress,
            selected: selected ? true : null,
            child: row,
          );
  }
}

/// "Общая карта" inside a sentence becomes "общая карта"; "USD" stays.
String lowerFirst(String text) {
  if (text.length < 2 || text[1] == text[1].toUpperCase()) return text;
  return text[0].toLowerCase() + text.substring(1);
}

/// A scheduled payment with the button that settles it.
class DueRow extends StatelessWidget {
  const DueRow(this.transaction,
      {super.key,
      required this.onPay,
      this.onTap,
      this.detail,
      this.sayOverdue = true});

  final Transaction transaction;
  final VoidCallback? onPay, onTap;
  final String? detail;
  final bool sayOverdue;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context), t = transaction;
    final day = ledger.dayOf(t.dateCreated);
    final isTransfer = ledger.pairOf(t) != null;
    final sum = TransactionSum(t, signed: !isTransfer);
    final button = onPay == null
        ? null
        : UiChip(
            isTransfer
                ? 'ui-move'.tr()
                : t.income
                    ? 'ui-receive'.tr()
                    : 'ui-pay'.tr(),
            onTap: onPay,
          );
    // In a narrow place or with large type the sum stands over the button.
    final least = MediaQuery.textScalerOf(context).scale(323);
    return LayoutBuilder(
      builder: (context, box) =>
          _row(context, ledger, day, sum, button, tight: box.maxWidth < least),
    );
  }

  Widget _row(BuildContext context, Ledger ledger, String day, Widget sum,
      Widget? button,
      {required bool tight}) {
    final t = transaction;
    return UiRow(
      leading: TransactionDisc(t),
      title: ledger.titleOf(t),
      subtitle: [
        if (sayOverdue && ledger.isOverdue(t)) 'ui-overdue'.tr(),
        day,
        if (detail != null) detail!,
      ].join(', '),
      onTap: onTap,
      trailing: button == null
          ? sum
          : tight
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [sum, const SizedBox(height: 4), button])
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [sum, const SizedBox(width: 10), button]),
    );
  }
}

/// The first row of a list that can grow.
class NewRow extends StatelessWidget {
  const NewRow(this.text, {super.key, required this.onTap, this.quiet = false});

  final String text;
  final VoidCallback onTap;

  /// For a list inside a form, where the black circle would be too much.
  final bool quiet;

  @override
  Widget build(BuildContext context) => UiRow(
        leading: UiIconDisc(
            icon: Icons.add_rounded,
            color: quiet ? UiColors.page : Colors.black,
            ink: quiet ? Colors.black : Colors.white),
        title: text,
        onTap: onTap,
      );
}

/// The three dots of a row: everything that can be done with it.
class RowDots extends StatelessWidget {
  const RowDots(this.name, {super.key, required this.onTap});

  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => UiPress(
        label: 'ui-actions-of'.tr(args: [name]),
        onTap: onTap,
        child: const SizedBox(
          width: 44,
          height: 62,
          child:
              Icon(Icons.more_vert_rounded, size: 24, color: Color(0xff555555)),
        ),
      );
}

/// The picture and words for an empty list.
class UiNothing extends StatelessWidget {
  const UiNothing(this.text, {super.key, this.picture = 'empty', this.action});

  final String text, picture;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 18, 24, 24),
        child: Column(children: [
          ExcludeSemantics(
            child: Image.asset('assets/images/empty/$picture.webp',
                height: 190, filterQuality: FilterQuality.medium),
          ),
          const SizedBox(height: 8),
          Text(text,
              textAlign: TextAlign.center,
              style: UiText.body.copyWith(color: const Color(0xff555555))),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ]),
      );
}

/// How full an envelope is: the one scale of the cards and the lists. Expense
/// shows what is left, income what has come.
class Gauge {
  Gauge(Ledger ledger, TransactionCategory category, DateTime month)
      : income = category.income,
        plan = ledger.plan.amountFor(category.categoryPk, month) ?? 0,
        used = ledger.usedIn(category, month);

  final bool income;
  final double plan, used;

  bool get over => !income && used > plan;
  bool get above => income && plan > 0 && used > plan;
  bool get idle => plan == 0 && used == 0;
  double get left => plan == 0 ? 0 : (income ? used / plan : 1 - used / plan);
  double get fill =>
      plan > 0 ? left.clamp(0, 1).toDouble() : (income && used > 0 ? 1 : 0);

  Color get ink => over
      ? UiColors.red
      : idle
          ? const Color(0x94000000)
          : Colors.black;

  /// A barely visible shadow: red below zero, green for more than planned.
  Color? get glow => over
      ? const Color(0x47e0262f)
      : above
          ? const Color(0x5212874a)
          : null;

  String get percent => plan == 0
      ? '—'
      : over
          ? '−${(-left * 100).round().clamp(1, 1 << 30)}%'
          : '${(left * 100).round()}%';

  /// Words for the small print: "Left 281 €".
  String say(Ledger ledger) {
    if (income) return '${'ui-received'.tr()} ${ledger.money(used)}';
    if (plan == 0) {
      return used > 0
          ? '${'ui-spent'.tr()} ${ledger.money(used)}'
          : 'ui-no-plan'.tr();
    }
    return over
        ? '${'ui-overspent'.tr()} ${ledger.money(used - plan)}'
        : '${'ui-left'.tr()} ${ledger.money(plan - used)}';
  }
}

/// An envelope as a full-width line whose colour is what is left in it.
class EnvelopeLine extends StatelessWidget {
  const EnvelopeLine(
    this.category,
    this.month, {
    super.key,
    required this.onTap,
    required this.onPlan,
  });

  final TransactionCategory category;
  final DateTime month;
  final VoidCallback onTap;
  final VoidCallback? onPlan;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final gauge = Gauge(ledger, category, month);
    final planned = gauge.plan > 0;
    return ScaleLine(
      color: ledger.toneOf(category).color,
      fill: gauge.fill,
      shadow: gauge.glow,
      onTap: onTap,
      label: '${category.name}. ${gauge.say(ledger)}',
      leading: CategoryDisc(category, color: Colors.white),
      title: category.name,
      subtitle: gauge.say(ledger),
      ink: gauge.ink,
      value: planned ? ledger.money(gauge.plan) : 'ui-set-plan'.tr(),
      valueDetail: planned ? gauge.percent : null,
      valueSize: planned ? 24 : 17,
      onValue: onPlan,
    );
  }
}

/// A row that is its own progress bar: colour runs from the left.
class ScaleLine extends StatelessWidget {
  const ScaleLine({
    super.key,
    required this.color,
    required this.fill,
    required this.leading,
    required this.title,
    required this.value,
    required this.onTap,
    this.subtitle,
    this.valueDetail,
    this.valueSize = 23,
    this.ink = Colors.black,
    this.shadow,
    this.onValue,
    this.label,
  });

  final Color color, ink;
  final Color? shadow;
  final double fill, valueSize;
  final Widget leading;
  final String title, value;
  final String? subtitle, valueDetail, label;
  final VoidCallback? onTap, onValue;

  @override
  Widget build(BuildContext context) {
    final right = Padding(
      padding: const EdgeInsets.only(right: 16, left: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(value,
              style: UiText.style(valueSize,
                  bold: true, color: ink, height: 1.15, tracking: -.03)),
          if (valueDetail != null)
            Text(valueDetail!,
                style: UiText.style(14,
                    color: ink.withValues(alpha: ink.a * .8), height: 1.25)),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      constraints: const BoxConstraints(minHeight: 68),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          if (shadow != null) BoxShadow(color: shadow!, blurRadius: 6)
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned.fill(
          child: FractionallySizedBox(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: fill.clamp(0, 1),
            child: ColoredBox(color: color),
          ),
        ),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: UiPress(
                onTap: onTap,
                label: label,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 68),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
                    child: Row(children: [
                      leading,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: UiText.row.copyWith(color: ink)),
                            if (subtitle != null)
                              Text(subtitle!,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: UiText.style(14,
                                      height: 1.25,
                                      color:
                                          ink.withValues(alpha: ink.a * .8))),
                          ],
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
            onValue == null
                ? IgnorePointer(child: right)
                : UiPress(
                    onTap: onValue,
                    label: valueDetail == null
                        ? '$title. $value'
                        : '$title. ${'ui-set-plan'.tr()}: $value',
                    child: right,
                  ),
          ]),
        ),
      ]),
    );
  }
}
