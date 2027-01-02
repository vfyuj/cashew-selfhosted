import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/accounts/account_actions.dart';
import 'package:cashew_selfhosted/ui/accounts/currency_picker.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/amount_sheet.dart';
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// A new account, or the look and currency of an existing one.
class AccountForm extends StatefulWidget {
  const AccountForm({super.key, this.account});

  final TransactionWallet? account;

  @override
  State<AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<AccountForm> {
  late final _old = widget.account;
  late final _name = TextEditingController(text: _old?.name ?? '')
    ..addListener(() => setState(() {}));
  late String _icon = _old?.iconName ?? 'wallet.png';
  late Color _color =
      _old == null ? UiColors.account : uiColor(_old!.colour);
  late String _currency = _old?.currency ?? Ledger.read(context).mainCurrency;
  double _start = 0;
  bool _recolored = false;

  /// Chosen once, so that a repeated save cannot add a second account.
  late final _key = _old?.walletPk ?? uuid.v4(), _startKey = uuid.v4();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _changed =>
      _name.text.trim() != (_old?.name ?? '') ||
      _icon != (_old?.iconName ?? 'wallet.png') ||
      _recolored ||
      _start != 0 ||
      _old != null && _currency != _old!.currency;

  Future<void> _save() async {
    final ledger = Ledger.read(context);
    final name = _name.text.trim();
    final account = (_old ??
            TransactionWallet(
              walletPk: _key,
              name: name,
              dateCreated: DateTime.now(),
              order: ledger.allAccounts.length,
              decimals: 2,
            ))
        .copyWith(
      name: name,
      iconName: Value(_icon),
      colour: Value(
          _recolored || _old == null ? uiHex(_color) : _old!.colour),
      currency: Value(_currency),
    );
    final saved = await uiCommit(
      context,
      () => database.transaction(() async {
        await database.createOrUpdateWallet(account);
        if (_start != 0) {
          await correctBalance(_key, _start,
              categoryName: 'balance-correction'.tr(), key: _startKey);
        }
      }),
    );
    if (saved && mounted) uiClose(context);
  }

  Color get _light {
    final tone = UiTone.of(_color);
    return tone.ink == Colors.white ? UiColors.mint : tone.color;
  }

  Future<void> _pickIcon() => showUiSheet<void>(
        context,
        title: 'ui-icon'.tr(),
        builder: (sheet) => IconGrid(
          value: (asset: _icon, emoji: null),
          emoji: false,
          color: _light,
          onChanged: (icon) {
            setState(() => _icon = icon.asset!);
            Navigator.pop(sheet);
          },
        ),
      );

  void _paint(Color color) => setState(() {
        _color = color;
        _recolored = true;
      });

  Future<void> _ownColor() async {
    final color = await pickCustomColor(context,
        initial: _color,
        name: _name.text.trim().isEmpty ? 'ui-account'.tr() : _name.text,
        icon: UiPicture(asset: _icon, size: 40));
    if (color != null && mounted) _paint(color);
  }

  Future<void> _pickCurrency() async {
    final code = await pickCurrency(context, _currency);
    if (code != null && mounted) setState(() => _currency = code);
  }

  Future<void> _startBalance() async {
    final answer = await askAmount(context,
        title: 'ui-balance-now'.tr(),
        initial: _start,
        signed: true,
        currency: _currency);
    if (answer != null && mounted) setState(() => _start = answer.$1);
  }

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: _changed,
        builder: (context, back) => _old == null
            ? _form(context, back, null)
            : WhileExists(
                find: (ledger) => ledger.walletsByPk[_old!.walletPk],
                builder: (context, account) => _form(context, back, account),
              ),
      );

  Widget _form(
      BuildContext context, VoidCallback back, TransactionWallet? account) {
    final ledger = Ledger.of(context);
    final own = UiTone.of(_color);
    final tone = account?.walletPk == ledger.mainWalletPk ? own.asMain : own;
    final white = tone.ink == Colors.white;
    return UiLayer(
      onBack: back,
      rare: [
        if (account != null)
          UiRare(Icons.more_horiz_rounded,
              text: 'ui-actions'.tr(),
              label: 'ui-actions'.tr(),
              onTap: () => showUiMenu(
                  context, account.name, accountActions(context, account))),
      ],
      dock: UiAction.dock((account == null ? 'ui-add-account' : 'ui-save').tr(),
          onTap: _name.text.trim().isEmpty ? null : _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: LayoutBuilder(
              builder: (context, box) => RayCard(
                tone: tone,
                // As on the home page.
                strength: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                      minHeight: box.maxWidth / UiShape.cardRatio - 34),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconSeal(
                          picture: UiPicture(asset: _icon, size: 56),
                          onTap: _pickIcon),
                      const SizedBox(height: 12),
                      UiField(
                        controller: _name,
                        hint: 'ui-name'.tr(),
                        maxLength: 30,
                        maxLines: 1,
                        ink: tone.ink,
                        color: white
                            ? const Color(0x8c000000)
                            : const Color(0x80ffffff),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          ColorDots(
              value: _color,
              colors: UiColors.accountSwatches,
              onChanged: _paint,
              onCustom: _ownColor),
          const SizedBox(height: 8),
          UiBox(children: [
            UiRow(
              title: 'ui-currency'.tr(),
              trailing: Text(
                  '${currencyName(_currency)}, ${Ledger.symbolOf(_currency)}',
                  style: UiText.style(15, color: UiColors.muted)),
              onTap: _pickCurrency,
            ),
            if (account == null)
              UiRow(
                title: 'ui-balance-now'.tr(),
                trailing: Text(ledger.money(_start, currency: _currency),
                    style: UiText.bodyBold),
                onTap: _startBalance,
              ),
          ]),
        ],
      ),
    );
  }
}
