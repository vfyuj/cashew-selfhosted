import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/struct/settings.dart' show appStateSettings;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/sheets.dart' show pickCategory;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Something on the bill, and who shares it. People are kept by key, so two of
/// them may have the same name.
class BillItem {
  BillItem(this.name, this.amount, this.sharedBy);

  final String name;
  final double amount;
  final Set<int> sharedBy;
}

/// A bill somebody here has paid for everyone. The draft lives until it is
/// recorded or cleared, or the app is closed.
class Bill {
  static Bill draft = Bill();

  /// Everyone else; 0 is whoever holds the phone.
  final Map<int, String> others = {};
  final List<BillItem> items = [];
  int _next = 1;

  void invite(String name) => others[_next++] = name;

  void leave(int person) {
    others.remove(person);
    for (final item in items) {
      item.sharedBy.remove(person);
      if (item.sharedBy.isEmpty) item.sharedBy.add(0);
    }
  }

  /// Somebody always pays for an item.
  void toggle(BillItem item, int person) {
    if (!item.sharedBy.remove(person)) {
      item.sharedBy.add(person);
    } else if (item.sharedBy.isEmpty) {
      item.sharedBy.add(person);
    }
  }

  double get total => items.fold(0, (sum, item) => sum + item.amount);

  /// Everyone's part, rounded so that together they are the whole bill. What
  /// rounding leaves over goes to the one who paid.
  Map<int, double> parts(int digits) {
    final result = <int, double>{
      for (final person in others.keys)
        person: double.parse(items
            .where((item) => item.sharedBy.contains(person))
            .fold(0.0, (sum, item) => sum + item.amount / item.sharedBy.length)
            .toStringAsFixed(digits))
    };
    final own = total - result.values.fold(0.0, (a, b) => a + b);
    return {0: double.parse(own.toStringAsFixed(digits)) + 0.0, ...result};
  }
}

class SplitPage extends StatefulWidget {
  const SplitPage({super.key});

  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  Bill get _bill => Bill.draft;
  bool _saving = false;

  static const _colors = [
    UiColors.peach,
    UiColors.mint,
    UiColors.lilac,
    UiColors.deepMint,
  ];

  String get _me {
    final name = (appStateSettings['username'] as String? ?? '').trim();
    return name.isEmpty ? 'ui-me'.tr() : name;
  }

  Map<int, String> get _people => {0: _me, ..._bill.others};

  Color _color(int person) => _colors[person % _colors.length];

  Future<void> _invite() async {
    final name = await askText(context,
        title: 'ui-who-else'.tr(),
        hint: 'ui-person-name'.tr(),
        action: 'ui-add'.tr(),
        maxLength: 30);
    if (name != null && mounted) setState(() => _bill.invite(name));
  }

  Future<void> _addItem() async {
    final name = await askText(context,
        title: 'ui-what-ordered'.tr(),
        hint: 'ui-item-example'.tr(),
        action: 'ui-enter-amount'.tr(),
        maxLength: 60);
    if (name == null || !mounted) return;
    final answer = await askAmount(context,
        title: name, currency: Ledger.read(context).mainCurrency);
    if (answer == null || answer.$1 <= 0 || !mounted) return;
    setState(
        () => _bill.items.add(BillItem(name, answer.$1, _people.keys.toSet())));
  }

  Future<void> _record(Map<int, double> parts) async {
    if (_saving) return;
    final category = await pickCategory(context,
        title: 'ui-category'.tr(), income: false);
    if (category == null || !mounted || _saving) return;
    _saving = true;
    final ledger = Ledger.read(context);
    final saved = await uiCommit(
      context,
      () => database.transaction(() async {
        for (final MapEntry(key: person, value: name) in _bill.others.entries) {
          final sum = parts[person]!;
          if (sum <= 0) continue;
          await addLoan(
            loan: Objective(
              objectivePk: uuid.v4(),
              type: ObjectiveType.loan,
              name: 'ui-bill-loan'.tr(args: [name]),
              amount: 0,
              order: 0,
              iconName: 'bill.png',
              dateCreated: ledger.now,
              income: true,
              archived: false,
              walletFk: ledger.mainWalletPk,
            ),
            recordPk: uuid.v4(),
            walletPk: ledger.mainWalletPk,
            sum: sum,
            categoryPk: category.$1.categoryPk,
            subcategoryPk: category.$2,
          );
        }
      }),
      done: 'ui-split-done'.tr(args: [ledger.money(parts[0]!)]),
    );
    _saving = false;
    if (!saved) return;
    Bill.draft = Bill();
    if (!mounted) return;
    final page = UiPlace.of(context) == UiPlace.page;
    if (!page) uiClose(context);
    UiGo.loans(page ? context : uiShellKey.currentContext ?? context,
        lent: true);
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final digits = ledger.digitsOf(ledger.mainCurrency);
    final people = _people, parts = _bill.parts(digits);
    final owed = _bill.total - parts[0]!;
    return UiLayer(
      title: 'ui-split-bill'.tr(),
      rare: [
        if (_bill.items.isNotEmpty || _bill.others.isNotEmpty)
          UiRare(Icons.close_rounded,
              text: 'ui-clear'.tr(),
              label: 'ui-clear'.tr(),
              onTap: () => setState(() => Bill.draft = Bill())),
      ],
      dock: UiAction.dock(
          'ui-record-loans'.tr(args: [ledger.money(owed > 0 ? owed : 0)]),
          onTap: owed >= .005 ? () => _record(parts) : null),
      child: UiMasonry(
        children: [
          UiBox(title: 'ui-who-shares'.tr(), children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                for (final MapEntry(key: person, value: name) in people.entries)
                  Semantics(
                    label: person == 0
                        ? null
                        : 'ui-remove-person'.tr(args: [name]),
                    child: UiChip(person == 0 ? name : '$name ×',
                        color: _color(person),
                        height: 48,
                        onTap: person == 0
                            ? null
                            : () => setState(() => _bill.leave(person))),
                  ),
                UiChip('ui-add'.tr(), height: 48, onTap: _invite),
              ]),
            ),
          ]),
          UiBox(
            title: 'ui-on-the-bill'.tr(),
            trailing: _bill.items.isEmpty ? null : ledger.money(_bill.total),
            children: [
              for (final item in _bill.items) ...[
                _line(item.name, ledger.money(item.amount),
                    onRemove: () => setState(() => _bill.items.remove(item))),
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final MapEntry(key: person, value: name)
                        in people.entries)
                      _Initial(
                        name,
                        label: '${item.name}: $name',
                        color: _color(person),
                        on: item.sharedBy.contains(person),
                        onTap: () => setState(() => _bill.toggle(item, person)),
                      ),
                  ]),
                ),
              ],
              UiRow(
                leading:
                    const UiIconDisc(asset: 'pencil.png', color: UiColors.page),
                title: 'ui-add-item'.tr(),
                onTap: _addItem,
              ),
            ],
          ),
          if (_bill.items.isNotEmpty)
            UiBox(title: 'ui-total'.tr(), children: [
              for (final MapEntry(key: person, value: name) in people.entries)
                _line(person == 0 ? 'ui-pays-bill'.tr(args: [name]) : name,
                    ledger.money(parts[person]!)),
            ]),
        ],
      ),
    );
  }

  Widget _line(String name, String sum, {VoidCallback? onRemove}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Expanded(child: Text(name, style: UiText.body)),
          const SizedBox(width: 10),
          Text(sum, style: UiText.bodyBold),
          if (onRemove != null)
            UiRound(Icons.close_rounded,
                label: 'ui-remove-person'.tr(args: [name]),
                size: 32,
                iconSize: 18,
                ink: UiColors.muted,
                onTap: onRemove),
        ]),
      );
}

class _Initial extends StatelessWidget {
  const _Initial(this.name,
      {required this.label,
      required this.color,
      required this.on,
      required this.onTap});

  final String name, label;
  final Color color;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => UiPress(
        onTap: onTap,
        selected: on,
        label: label,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              color: on ? color : UiColors.page, shape: BoxShape.circle),
          child: MediaQuery.withNoTextScaling(
            child: Text(name.characters.first.toUpperCase(),
                style: UiText.style(15,
                    bold: true,
                    color: on ? Colors.black : const Color(0xff777777))),
          ),
        ),
      );
}
