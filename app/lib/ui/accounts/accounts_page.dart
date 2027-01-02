import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:cashew_selfhosted/ui/accounts/account_actions.dart';
import 'package:cashew_selfhosted/ui/accounts/main_account.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

class AccountDisc extends StatelessWidget {
  const AccountDisc(this.account, {super.key});

  final TransactionWallet account;

  @override
  Widget build(BuildContext context) => UiIconDisc(
      asset: account.iconName, color: UiTone.parse(account.colour).color);
}

/// All accounts in this person's order.
class AccountsPage extends StatefulWidget {
  const AccountsPage({super.key});

  @override
  State<AccountsPage> createState() => _AccountsPageState();
}

class _AccountsPageState extends State<AccountsPage> {
  /// The order just made by hand, until it is saved.
  AccountPlaces? _moved;

  Future<void> _move(int from, int to) async {
    final ledger = Ledger.read(context);
    final next = AccountPlaces.of(ledger).move(from, to);
    setState(() => _moved = next);
    final saved = await uiSetting(context, () => next.save(ledger));
    if (!mounted) return;
    setState(() => _moved = null);
    final main = ledger.walletsByPk[next.order.first]!;
    if (saved && main.currency != ledger.mainCurrency) {
      uiToast(context,
          'ui-main-currency'.tr(args: [(main.currency ?? '').toUpperCase()]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final accounts = [
      if (_moved == null)
        ...ledger.accounts
      else
        for (final pk in _moved!.order)
          if (ledger.walletsByPk[pk] case final account?) account
    ];
    return UiLayer(
      title: 'ui-accounts'.tr(),
      rare: [
        if (ledger.allAccounts.length > ledger.accounts.length)
          UiRare(Icons.archive_outlined,
              text: 'ui-archive'.tr(),
              label: 'ui-archive'.tr(),
              onTap: () => showAccountArchive(context)),
      ],
      dock: accounts.length < 2
          ? null
          : UiAction.dock('ui-do-transfer'.tr(),
              onTap: () => UiGo.transferFrom(context, accounts.first.walletPk)),
      // Three buttons share the row with the name, so very large type would
      // break the name apart.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 776),
            child: LayoutBuilder(
                builder: (context, box) => _list(context, ledger, accounts,
                    icons: UiPlace.of(context) == UiPlace.page &&
                        box.maxWidth >= 640)),
          ),
        ),
      ),
    );
  }

  /// The actions of a row in the order of their icons.
  static const _slots = [
    [Icons.edit_outlined],
    [Icons.arrow_forward_rounded],
    [Icons.balance_rounded],
    [Icons.star_outline_rounded, Icons.star_rounded],
    [Icons.visibility_outlined, Icons.visibility_off_outlined],
    [Icons.merge_rounded],
    [Icons.archive_outlined],
    [Icons.delete_outline_rounded],
  ];

  Widget _list(
          BuildContext context, Ledger ledger, List<TransactionWallet> accounts,
          {required bool icons}) =>
      UiBox(children: [
        NewRow('ui-new-account'.tr(), onTap: () => UiGo.newAccount(context)),
        UiReorder(
          onMove: _move,
          children: [
            for (final (i, account) in accounts.indexed)
              Row(key: ValueKey(account.walletPk), children: [
                Expanded(
                  child: UiRow(
                    leading: AccountDisc(account),
                    title: account.name,
                    subtitle: ledger.money(ledger.balanceOf(account.walletPk),
                        currency: account.currency),
                    onTap: () => UiGo.account(context, account),
                  ),
                ),
                if (i > 0 && !icons) _eye(context, account),
                RowActions(account.name,
                    accountActions(context, account, row: true, eye: icons),
                    slots: _slots, icons: icons),
                if (accounts.length > 1) UiGrip(i),
              ]),
          ],
        ),
      ]);

  Widget _eye(BuildContext context, TransactionWallet account) {
    final hidden = isWalletHiddenForCurrentUser(account.walletPk);
    return UiPress(
      label: 'ui-on-home'.tr(args: [account.name]),
      toggled: !hidden,
      onTap: () => toggleOnHome(context, account),
      child: SizedBox(
        width: 44,
        height: 62,
        child: Icon(
            hidden ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            size: 22,
            color: hidden ? const Color(0xffa0a0a0) : const Color(0xff555555)),
      ),
    );
  }
}

Future<void> showAccountArchive(BuildContext page) => showUiSheet<void>(
      page,
      title: 'ui-archive'.tr(),
      builder: (context) {
        final ledger = Ledger.of(context);
        return Column(children: [
          for (final account in ledger.allAccounts)
            if (ledger.archivedWallets.contains(account.walletPk))
              UiRow(
                leading: AccountDisc(account),
                title: account.name,
                subtitle: ledger.money(ledger.balanceOf(account.walletPk),
                    currency: account.currency),
                trailing: UiChip('ui-return'.tr(), onTap: () {
                  Navigator.pop(context);
                  returnAccount(page, account);
                }),
                onTap: () {
                  Navigator.pop(context);
                  UiGo.account(page, account);
                },
              ),
        ]);
      },
    );
