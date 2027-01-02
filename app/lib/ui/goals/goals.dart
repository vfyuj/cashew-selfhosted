import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart' show CardHead;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

// Goals have no prototype. They follow loans and envelopes: a row is its own
// scale, and one goal is a card with its transactions under it.

extension GoalLook on GoalLine {
  UiTone get tone => UiTone.parse(goal.colour);

  Widget disc({Color color = Colors.white, double size = 46}) => UiIconDisc(
      asset: goal.iconName ?? 'target.png',
      emoji: goal.emojiIconName,
      color: color,
      size: size);

  /// What to put aside every month to be in time; null when nothing to say.
  String? pace(Ledger ledger) {
    final end = goal.endDate;
    if (end == null || reached) return null;
    final day = ledger.dayInside(end);
    final months = (end.year - ledger.now.year) * 12 +
        end.month -
        ledger.now.month +
        (end.day > ledger.now.day ? 1 : 0);
    if (!goal.income || months < 1) return 'ui-range-to'.tr(args: [day]);
    return 'ui-goal-pace'
        .tr(args: [day, ledger.money(left / months, currency: currency)]);
  }
}

class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final open = ledger.goals.where((g) => !g.goal.archived).toList();
    final closed = ledger.goals.where((g) => g.goal.archived).toList();
    return UiLayer(
      title: 'ui-goals'.tr(),
      rare: [
        UiRare(Icons.add_rounded,
            text: 'ui-new-goal'.tr(),
            label: 'ui-new-goal'.tr(),
            onTap: () => UiGo.goalForm(context)),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          UiMasonry(children: [
            for (final line in open) _row(context, ledger, line),
            if (_closed)
              for (final line in closed) _row(context, ledger, line),
          ]),
          if (ledger.goals.isEmpty) UiNothing('ui-no-goals'.tr()),
          if (closed.isNotEmpty && !_closed)
            UiQuietAction('ui-show-closed'.tr(args: ['${closed.length}']),
                onTap: () => setState(() => _closed = true)),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Ledger ledger, GoalLine line) => Padding(
      key: ValueKey(line.goal.objectivePk),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ScaleLine(
        color: line.tone.color,
        fill: line.part,
        leading: line.disc(),
        title: line.goal.name,
        subtitle: line.reached
            ? 'ui-goal-reached'.tr()
            : '${'ui-left'.tr()} '
                '${ledger.money(line.left, currency: line.currency)}',
        value: ledger.money(line.done, currency: line.currency),
        valueDetail: 'ui-of'
            .tr(args: [ledger.money(line.total, currency: line.currency)]),
        onTap: () => UiGo.goal(context, line.goal.objectivePk),
      ));
}

class GoalPage extends StatelessWidget {
  const GoalPage(this.goalPk, {super.key});

  final String goalPk;

  @override
  Widget build(BuildContext context) => WhileExists(
        find: (ledger) =>
            ledger.goals.where((g) => g.goal.objectivePk == goalPk).firstOrNull,
        builder: _page,
      );

  Widget _page(BuildContext context, GoalLine line) {
    final ledger = Ledger.of(context), goal = line.goal;
    final records =
        ledger.transactions.where((t) => t.objectiveFk == goalPk).toList();
    String money(double x) => ledger.money(x, currency: line.currency);
    final pace = line.pace(ledger);
    return UiLayer(
      rare: [
        UiRare(Icons.more_horiz_rounded,
            text: 'ui-actions'.tr(),
            label: 'ui-actions'.tr(),
            onTap: () =>
                showUiMenu(context, goal.name, _actions(context, line))),
      ],
      dock: goal.archived
          ? UiAction.dock('ui-open-again'.tr(),
              color: line.tone.color,
              onTap: () => uiCommit(
                  context, () => closeObjective(goalPk, closed: false)))
          : UiAction.dock(
              (goal.income ? 'ui-top-up' : 'ui-record-expense').tr(),
              color: line.tone.color,
              onTap: () => UiGo.towardsGoal(context, goal)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: RayCard(
              tone: line.tone,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CardHead(
                    picture:
                        line.disc(color: const Color(0x8cffffff), size: 50),
                    title: goal.name,
                    detail: line.reached
                        ? 'ui-goal-reached'.tr()
                        : pace ??
                            (goal.income ? 'ui-goal-save' : 'ui-goal-spend')
                                .tr(),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: BigSum(money(line.done), size: 62),
                  ),
                  InMain(line.done, line.currency),
                  ScaleText(
                    line.reached ? '' : '${'ui-left'.tr()} ${money(line.left)}',
                    'ui-of'.tr(args: [money(line.total)]),
                    value: line.part,
                  ),
                ],
              ),
            ),
          ),
          UiBox(title: 'ui-transactions'.tr(), children: [
            if (records.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 12),
                child: Text('ui-goal-empty'.tr(),
                    style:
                        UiText.body.copyWith(color: const Color(0xff555555))),
              ),
            for (final t in records)
              TransactionRow(t,
                  key: ValueKey(t.transactionPk),
                  onTap: () => UiGo.transaction(context, t)),
          ]),
        ],
      ),
    );
  }

  List<UiMenuItem> _actions(BuildContext context, GoalLine line) => [
        UiMenuItem('ui-edit'.tr(), () => UiGo.goalForm(context, line.goal),
            icon: Icons.edit_outlined),
        if (!line.goal.archived)
          UiMenuItem(
              'ui-close-goal'.tr(),
              () => uiCommit(
                  context, () => closeObjective(goalPk, closed: true),
                  done: 'ui-goal-closed'.tr()),
              detail: 'ui-can-return'.tr(),
              icon: Icons.archive_outlined),
        UiMenuItem('ui-delete'.tr(), () => _delete(context, line),
            detail: 'ui-transactions-stay'.tr(),
            icon: Icons.delete_outline_rounded),
      ];

  Future<void> _delete(BuildContext context, GoalLine line) async {
    final sure = await askUi(context,
        title: 'ui-delete-one'.tr(args: [line.goal.name]),
        message: 'ui-delete-goal-about'.tr(),
        confirm: 'ui-delete'.tr());
    if (sure != true || !context.mounted) return;
    await uiCommit(context, () => deleteObjective(line.goal),
        done: 'ui-deleted'.tr());
  }
}
