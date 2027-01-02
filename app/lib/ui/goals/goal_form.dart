import 'package:cashew_selfhosted/colors.dart' show toHexString;
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

class GoalForm extends StatefulWidget {
  const GoalForm({super.key, this.goal});

  final Objective? goal;

  @override
  State<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends State<GoalForm> {
  late final _old = widget.goal;
  final _key = uuid.v4();
  late final _name = TextEditingController(text: _old?.name ?? '')
    ..addListener(() => setState(() {}));
  late UiIconChoice _icon =
      (asset: _old?.iconName ?? 'target.png', emoji: _old?.emojiIconName);
  late Color _color =
      _old == null ? UiColors.mint : UiTone.parse(_old!.colour).color;
  late double _total = _old?.amount.abs() ?? 0;
  late bool _income = _old?.income ?? true;
  late DateTime? _end = _old?.endDate;
  late String _wallet = _old?.walletFk ?? Ledger.read(context).mainWalletPk;
  bool _touched = false, _recolored = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _edit(VoidCallback change) => setState(() {
        change();
        _touched = true;
      });

  Future<void> _save() async {
    final name = _name.text.trim();
    final goal = (_old ??
            Objective(
              objectivePk: _key,
              type: ObjectiveType.goal,
              name: name,
              amount: _total,
              order: 0,
              dateCreated: Ledger.read(context).now,
              income: _income,
              pinned: false,
              archived: false,
              walletFk: _wallet,
            ))
        .copyWith(
      name: name,
      amount: _total,
      income: _income,
      walletFk: _wallet,
      endDate: Value(_end),
      colour: Value(
          _recolored || _old == null ? toHexString(_color) : _old!.colour),
      iconName: Value(_icon.asset),
      emojiIconName: Value(_icon.emoji),
    );
    final saved =
        await uiCommit(context, () => saveObjective(goal, isNew: _old == null));
    if (saved && mounted) uiClose(context);
  }

  Future<void> _sum() async {
    final ledger = Ledger.read(context);
    final currency = ledger.currencyOf(_wallet);
    final answer = await askAmount(
      context,
      title: 'ui-goal-sum'.tr(),
      initial: _total,
      currency: currency,
      currencies: {
        currency,
        for (final w in ledger.accounts) ledger.currencyOf(w.walletPk)
      }.toList(),
      color: _color,
    );
    if (answer == null || !mounted) return;
    _edit(() {
      _total = answer.$1;
      if (answer.$2 != currency) {
        _wallet = ledger.accounts
            .firstWhere((w) => ledger.currencyOf(w.walletPk) == answer.$2)
            .walletPk;
      }
    });
  }

  Future<void> _pickEnd() async {
    final now = Ledger.read(context).now;
    final day = await pickUiDate(context,
        title: 'ui-last-day'.tr(),
        initial: _end ?? DateTime(now.year + 1, now.month, now.day, 23, 59),
        now: now,
        shortcuts: false);
    if (day != null && mounted) _edit(() => _end = day);
  }

  void _askEnd() => _end == null
      ? _pickEnd()
      : showUiMenu(context, 'ui-last-day'.tr(), [
          UiMenuItem('ui-choose-date'.tr(), _pickEnd),
          UiMenuItem('ui-no-end'.tr(), () => _edit(() => _end = null)),
        ]);

  void _paint(Color color) => _edit(() {
        _color = color;
        _recolored = true;
      });

  Future<void> _ownColor() async {
    final color = await pickCustomColor(context,
        initial: _color,
        name: _name.text.trim().isEmpty ? 'ui-goal'.tr() : _name.text,
        icon: UiPicture(asset: _icon.asset, emoji: _icon.emoji, size: 40));
    if (color != null && mounted) _paint(color);
  }

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: _touched || _name.text.trim() != (_old?.name ?? ''),
        builder: _form,
      );

  Widget _form(BuildContext context, VoidCallback back) {
    final ledger = Ledger.of(context);
    return UiLayer(
      onBack: back,
      dock: UiAction.dock((_old == null ? 'ui-add-goal' : 'ui-save').tr(),
          onTap: _name.text.trim().isEmpty || _total <= 0 ? null : _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: SumCard(
              tone: UiTone.of(_color),
              sum: ledger.money(_total, currency: ledger.currencyOf(_wallet)),
              empty: _total == 0,
              onSum: _sum,
              icon: _icon,
              onIcon: (icon) => _edit(() => _icon = icon),
              name: _name,
              hint: 'ui-goal-name'.tr(),
            ),
          ),
          ColorDots(value: _color, onChanged: _paint, onCustom: _ownColor),
          const SizedBox(height: 8),
          UiBox(children: [
            UiPair(
              ('ui-goal-save'.tr(), 'ui-goal-spend'.tr()),
              second: !_income,
              onChanged: (spend) => _edit(() => _income = !spend),
            ),
            UiRow(
              title: 'ui-last-day'.tr(),
              trailing: Text(
                  _end == null ? 'ui-no-end'.tr() : ledger.dayOf(_end!),
                  style: UiText.style(15, color: UiColors.muted)),
              onTap: _askEnd,
            ),
          ]),
        ],
      ),
    );
  }
}
