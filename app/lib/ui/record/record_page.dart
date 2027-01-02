import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show freshTransactions;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/files.dart';
import 'package:cashew_selfhosted/ui/record/sheets.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Where a save stands. The form stays open until the server has answered.
enum _Saving { no, sending, noConnection, checking, notSaved }

/// Recording, changing or transferring: a category, a sum, then the card.
class RecordPage extends StatefulWidget {
  /// Something new. [account] is where it was opened from. With [to] it is a
  /// transfer between the two accounts.
  const RecordPage({super.key, this.account, this.to}) : transaction = null;

  const RecordPage.edit(Transaction this.transaction, {super.key})
      : account = null,
        to = null;

  final Transaction? transaction;
  final String? account, to;

  @override
  State<RecordPage> createState() => _RecordPageState();
}

class _RecordPageState extends State<RecordPage> {
  late final RecordDraft draft;
  late final TextEditingController _title;
  final _accountKeys = <String, GlobalKey>{};

  /// True while a category or a pair of accounts is being chosen.
  late bool _choosing;

  /// The kind under the thumb; the draft gets it together with the choice.
  late RecordKind _tab;
  var _saving = _Saving.no;
  Set<String> _storedFiles = {};

  @override
  void initState() {
    super.initState();
    final ledger = Ledger.read(context);
    if (widget.transaction != null) {
      draft = RecordDraft.edit(ledger, widget.transaction!);
      _storedFiles = draft.files.toSet();
      _choosing = false;
    } else {
      final account = widget.account ?? ledger.mainWalletPk;
      draft = RecordDraft(
        kind: widget.to == null ? RecordKind.expense : RecordKind.transfer,
        walletPk: account,
        toWalletPk: widget.to ??
            ledger.accounts
                .where((w) => w.walletPk != account)
                .firstOrNull
                ?.walletPk,
        date: _now(ledger),
      );
      _choosing = widget.to == null;
      if (!_choosing) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _amount());
      }
    }
    _tab = draft.kind;
    _title = TextEditingController(text: draft.title)
      ..addListener(() => draft.title = _title.text);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAccount());
  }

  /// The moment of recording, on the day the ledger shows as today.
  static DateTime _now(Ledger ledger) {
    final now = DateTime.now();
    return DateUtils.isSameDay(now, ledger.now) ? now : ledger.now;
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  void _showAccount() {
    final card = _accountKeys[draft.walletPk]?.currentContext;
    if (card != null) Scrollable.ensureVisible(card, alignment: .5);
  }

  // --- Choosing --------------------------------------------------------------

  Future<void> _pickCategory(TransactionCategory category) async {
    String? sub;
    if (Ledger.read(context).subcategoriesOf(category).isNotEmpty) {
      sub = await pickSubcategory(context, category);
      if (sub == null || !mounted) return;
      if (sub.isEmpty) sub = null;
    }
    setState(() {
      draft
        ..kind = _tab
        ..categoryPk = category.categoryPk
        ..subcategoryPk = sub;
      _choosing = false;
    });
    _afterChoice();
  }

  void _pickTransfer() {
    setState(() {
      draft
        ..kind = RecordKind.transfer
        ..isLoan = false
        ..loanPk = null;
      if (draft.regularity == Regularity.subscription) {
        draft.regularity = Regularity.repeating;
      }
      _choosing = false;
    });
    _afterChoice();
  }

  void _afterChoice() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAccount());
    if (draft.input.text.isEmpty) _amount();
  }

  Future<void> _amount({bool other = false}) async {
    await editAmount(context, draft, color: _color, other: other);
    if (mounted) setState(() {});
  }

  Future<void> _date() async {
    final day = await pickUiDate(context,
        title: 'ui-date'.tr(),
        initial: draft.date,
        now: Ledger.read(context).now);
    if (day != null && mounted) setState(() => draft.date = day);
  }

  Future<void> _open(Future<void> Function(BuildContext, RecordDraft) sheet) async {
    await sheet(context, draft);
    if (mounted) setState(() {});
  }

  Future<void> _files() async {
    final files = await editFiles(context, draft.files, stored: _storedFiles);
    if (mounted) setState(() => draft.files = files);
  }

  Color get _color => _colorOf(draft.kind);
  static Color _colorOf(RecordKind kind) => switch (kind) {
        RecordKind.expense => UiColors.peach,
        RecordKind.income => UiColors.mint,
        RecordKind.transfer => UiColors.lilac,
      };

  // --- Leaving ---------------------------------------------------------------

  Future<void> _back() async {
    if (_saving == _Saving.sending) return;
    if (!_choosing && !draft.isEdit && widget.to == null) {
      return setState(() {
        _choosing = true;
        _tab = draft.kind;
      });
    }
    if (_choosing && draft.isEdit) return setState(() => _choosing = false);
    if (draft.isChanged && _saving != _Saving.checking) {
      final stay = await askUi(
        context,
        title: 'ui-drop-question'.tr(),
        message: 'ui-drop-about'.tr(),
        confirm: 'ui-go-back'.tr(),
        alternative: 'ui-dont-save'.tr(),
      );
      if (stay != false || !mounted) return;
      deleteUnusedFiles(draft.files.toSet().difference(_storedFiles));
    }
    Navigator.of(context).pop();
  }

  // --- Saving ----------------------------------------------------------------

  Future<void> _save() async {
    if (_saving == _Saving.sending || _saving == _Saving.checking) return;
    final ledger = Ledger.read(context);
    setState(() => _saving = _Saving.sending);
    try {
      _saved(await draft.save(ledger));
    } on WriteNotSent {
      _stay(_Saving.noConnection);
    } on WriteLost catch (failure) {
      _stay(_Saving.checking);
      final saved = await failure.saved;
      if (!mounted) return;
      if (saved) {
        uiToast(context, 'ui-was-saved'.tr());
        _saved({for (final row in draft.rows(ledger)) row.transactionPk});
      } else {
        _stay(_Saving.notSaved);
      }
    } on WriteConflict catch (failure) {
      _stay(_Saving.no);
      if (mounted) await _compare(failure);
    } on WriteRefused {
      _stay(_Saving.no);
      if (mounted) uiToast(context, 'ui-refused'.tr());
    }
  }

  void _stay(_Saving state) {
    if (mounted) setState(() => _saving = state);
  }

  void _saved(Set<String> keys) {
    freshTransactions.value = keys;
    Future.delayed(const Duration(seconds: 2), () {
      if (identical(freshTransactions.value, keys)) {
        freshTransactions.value = const {};
      }
    });
    if (mounted) Navigator.of(context).pop(true);
  }

  /// Somebody else saved this transaction first: both versions side by side.
  Future<void> _compare(WriteConflict failure) async {
    final ledger = Ledger.read(context);
    final key = (draft.original ?? draft.rows(ledger).last).transactionPk;
    final now = failure.rows
        .where((r) => r['id'] == key)
        .map((r) => r['row'] as Map<String, dynamic>?)
        .firstOrNull;
    final mine =
        draft.rows(ledger).firstWhere((t) => t.transactionPk == key);
    String named(String? pk) => ledger.categoriesByPk[pk]?.name ?? '';
    String title(String? name, String? category) =>
        name?.trim().isNotEmpty == true ? name!.trim() : named(category);
    final rows = now == null
        ? [('', 'ui-deleted'.tr(), ledger.moneyOf(mine))]
        : [
            (
              'ui-amount'.tr(),
              ledger.money((now['amount'] as num).toDouble(),
                  currency: ledger.currencyOf('${now['wallet_fk']}'),
                  plus: true),
              ledger.moneyOf(mine)
            ),
            (
              'ui-title'.tr(),
              title(now['name'] as String?, now['category_fk'] as String?),
              title(mine.name, mine.categoryFk)
            ),
            (
              'ui-category'.tr(),
              named(now['category_fk'] as String?),
              named(mine.categoryFk)
            ),
            (
              'ui-account'.tr(),
              ledger.walletsByPk[now['wallet_fk']]?.name ?? '',
              ledger.walletsByPk[mine.walletFk]?.name ?? ''
            ),
            if (_dateOf(now['date_created']) case final date?)
              (
                'ui-date'.tr(),
                ledger.dayOf(date),
                ledger.dayOf(mine.dateCreated)
              ),
          ].where((r) => r.$2 != r.$3).toList();
    final keep = await showUiSheet<bool>(
      context,
      title: 'ui-changed-title'.tr(),
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ComparedRows(rows,
              before: 'ui-now'.tr(), after: 'ui-yours'.tr(), color: _color),
          const SizedBox(height: 20),
          UiAction('ui-keep-current'.tr(),
              onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 4),
          UiQuietAction('ui-write-mine'.tr(),
              onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
    if (!mounted || keep == null) return;
    if (!keep) return _save();
    deleteUnusedFiles(draft.files.toSet().difference(_storedFiles));
    Navigator.of(context).pop();
  }

  static DateTime? _dateOf(Object? stored) => stored is num
      ? DateTime.fromMillisecondsSinceEpoch(stored.toInt() * 1000)
      : DateTime.tryParse('$stored');

  // --- Actions of a stored transaction ---------------------------------------

  void _more() {
    final t = draft.original!;
    final wasDue = t.paid && isRepeating(t);
    showUiMenu(context, 'ui-transaction'.tr(), [
      UiMenuItem('ui-duplicate'.tr(), () {
        setState(() {
          draft.duplicate(_now(Ledger.read(context)));
          _storedFiles = draft.files.toSet();
        });
      },
          detail: 'ui-duplicate-about'.tr(),
          icon: Icons.content_copy_rounded),
      if (wasDue)
        UiMenuItem('ui-undo-payment'.tr(), () => _undoPayment(t),
            detail: 'ui-undo-payment-about'.tr(), icon: Icons.undo_rounded),
      UiMenuItem('ui-delete'.tr(), () => _delete(t),
          detail: 'ui-delete-about'.tr(), icon: Icons.delete_outline_rounded),
    ]);
  }

  Future<void> _undoPayment(Transaction t) async {
    final navigator = Navigator.of(context);
    if (await uiCommit(context, () => undoPayment(t),
        done: 'ui-payment-undone'.tr())) navigator.pop();
  }

  Future<void> _delete(Transaction t) async {
    if (await deleteTransaction(context, t) && mounted) {
      Navigator.of(context).pop();
    }
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: AbsorbPointer(
          absorbing: _saving == _Saving.sending,
          child: _choosing ? _chooser(context) : _form(context),
        ),
      );

  Widget _chooser(BuildContext context) {
    final ledger = Ledger.of(context);
    final kinds = [
      if (!draft.isEdit || !draft.isTransfer) ...[
        RecordKind.expense,
        RecordKind.income,
      ],
      if (draft.isEdit ? draft.isTransfer : ledger.accounts.length > 1)
        RecordKind.transfer,
    ];
    return UiLayer(
      white: true,
      onBack: _back,
      title: (_tab == RecordKind.transfer
              ? 'ui-between-accounts'
              : 'ui-choose-category')
          .tr(),
      dock: kinds.length < 2
          ? null
          : UiSegments(
              labels: [
                for (final kind in kinds)
                  switch (kind) {
                    RecordKind.expense => 'ui-expense'.tr(),
                    RecordKind.income => 'ui-income-one'.tr(),
                    RecordKind.transfer => 'ui-transfer'.tr(),
                  }
              ],
              index: kinds.indexOf(_tab),
              color: _colorOf(_tab),
              onChanged: (i) => setState(() => _tab = kinds[i]),
            ),
      child: _tab == RecordKind.transfer
          ? _accounts(ledger)
          : CategoryGrid(
              income: _tab == RecordKind.income, onPick: _pickCategory),
    );
  }

  Widget _accounts(Ledger ledger) {
    Future<void> pick(bool from) async {
      final pk = await pickAccount(
        context,
        title: (from ? 'ui-from' : 'ui-to').tr(),
        selected: from ? draft.walletPk : draft.toWalletPk,
      );
      if (pk == null || !mounted) return;
      setState(() => from
          ? draft.setAccounts(ledger, from: pk)
          : draft.setAccounts(ledger, to: pk));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(alignment: Alignment.center, children: [
            Column(children: [
              AccountStrip(ledger.walletsByPk[draft.walletPk]!,
                  label: 'ui-from'.tr(),
                  height: 92,
                  radius: 24,
                  onTap: () => pick(true)),
              const SizedBox(height: 8),
              AccountStrip(ledger.walletsByPk[draft.toWalletPk]!,
                  label: 'ui-to'.tr(),
                  height: 92,
                  radius: 24,
                  onTap: () => pick(false)),
            ]),
            UiRound(
              Icons.swap_vert_rounded,
              size: 52,
              label: 'ui-swap'.tr(),
              onTap: () => setState(() =>
                  draft.setAccounts(ledger, from: draft.toWalletPk)),
            ),
        ]),
        const SizedBox(height: 28),
        UiAction('ui-next'.tr(), onTap: _pickTransfer),
      ],
    );
  }

  Widget _form(BuildContext context) {
    final ledger = Ledger.of(context);
    return UiLayer(
      onBack: _back,
      rare: [
        if (!draft.isTransfer)
          UiRare(Icons.person_rounded,
              text: 'ui-loan'.tr(),
              label: 'ui-loan'.tr(),
              on: draft.isLoan,
              color: _color,
              onTap: () => _open(editLoan)),
        UiRare(Icons.attach_file_rounded,
            text: 'ui-attachment'.tr(),
            label: 'ui-attachment'.tr(),
            on: draft.files.isNotEmpty,
            color: _color,
            onTap: _files),
        if (draft.isEdit)
          UiRare(Icons.more_horiz_rounded,
              label: 'ui-actions'.tr(), onTap: _more),
      ],
      dock: _dock(ledger),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _card(ledger),
          ),
          const SizedBox(height: 10),
          if (!draft.isTransfer)
            AccountPicker(
              selected: draft.walletPk,
              keys: _accountKeys,
              balanceOf: (account) => _balanceAfter(ledger, account),
              onPick: (pk) => setState(() => draft.walletPk = pk),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: UiField(
              controller: _title,
              hint: 'ui-title'.tr(),
              maxLength: TITLE_LIMIT,
            ),
          ),
        ],
      ),
    );
  }

  /// The chosen account's balance once this is saved; null when it will not
  /// move yet, or for the other accounts.
  double? _balanceAfter(Ledger ledger, TransactionWallet account) {
    if (account.walletPk != draft.walletPk || !draft.canSave(ledger)) {
      return null;
    }
    final row = draft.rows(ledger).single;
    final old = draft.original;
    if (!row.paid) return null;
    return ledger.balanceOf(account.walletPk) +
        row.amount -
        (old != null && old.paid && old.walletFk == account.walletPk
            ? old.amount
            : 0);
  }

  Widget _card(Ledger ledger) {
    final category = ledger.categoriesByPk[draft.categoryPk];
    final sub = ledger.categoriesByPk[draft.subcategoryPk];
    final transfer = draft.isTransfer;
    final from = ledger.walletsByPk[draft.walletPk]?.name ?? '';
    final to = ledger.walletsByPk[draft.toWalletPk]?.name ?? '';
    final amount = draft.amount(ledger);
    final sum = ledger.money(amount, currency: draft.typedCurrency(ledger));
    return RayCard(
      tone: transfer ? UiTone.of(UiColors.lilac) : ledger.toneOf(category),
      child: LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          constraints: BoxConstraints(
              minHeight: (box.maxWidth + 36) / UiShape.cardRatio - 34),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              CardHead(
                picture: transfer
                    ? const UiIconDisc(
                        icon: Icons.swap_vert_rounded,
                        color: Color(0x8cffffff),
                        size: 50)
                    : CategoryDisc(sub ?? category,
                        color: const Color(0x8cffffff), size: 50),
                title: transfer ? '$from → $to' : category?.name ?? '',
                detail: transfer
                    ? 'ui-transfer'.tr()
                    : sub?.name ??
                        (draft.isIncome ? 'ui-income-one' : 'ui-expense').tr(),
                onTap: () => setState(() {
                  _choosing = true;
                  _tab = draft.kind;
                }),
              ),
              const SizedBox(height: 8),
              UiPress(
                onTap: _amount,
                label: '${'ui-amount'.tr()}: $sum',
                child: Opacity(
                  opacity: amount > 0 ? 1 : .35,
                  child: BigSumText(sum),
                ),
              ),
              if (draft.isExchange(ledger) && amount > 0)
                OtherSum(draft, onTap: () => _amount(other: true)),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                UiChip(ledger.dayOf(draft.date),
                    icon: Icons.calendar_today_rounded,
                    color: Colors.white,
                    onTap: _date),
                if (!draft.isLoan || draft.loanPk != null)
                  UiChip(
                      draft.regularity == Regularity.once
                          ? 'ui-once'.tr()
                          : draft.every.label,
                      icon: Icons.repeat_rounded,
                      color: Colors.white,
                      onTap: () => _open(editRegularity)),
              ]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dock(Ledger ledger) {
    final ready = draft.canSave(ledger);
    final message = switch (_saving) {
      _Saving.noConnection => 'ui-form-waits'.tr(),
      _Saving.checking => 'ui-form-checking'.tr(),
      _Saving.notSaved => 'ui-form-not-saved'.tr(),
      _ => null,
    };
    return DockAction(
      message: message,
      color: _color,
      text: switch (_saving) {
        _Saving.sending => 'ui-saving'.tr(),
        _Saving.noConnection ||
        _Saving.checking ||
        _Saving.notSaved =>
          'ui-try-again'.tr(),
        _Saving.no => !ready
            ? 'ui-enter-amount'.tr()
            : (draft.isTransfer ? 'ui-do-transfer' : 'ui-save').tr(),
      },
      onTap: _saving == _Saving.sending || _saving == _Saving.checking
          ? null
          : ready
              ? _save
              : _amount,
    );
  }
}

/// Deletes after a question and offers to take it back.
Future<bool> deleteTransaction(BuildContext context, Transaction t) async {
  final ledger = Ledger.read(context);
  final account = ledger.walletsByPk[t.walletFk];
  final sure = await askUi(
    context,
    title: 'ui-delete-one'.tr(args: [ledger.titleOf(t)]),
    message: t.paid
        ? 'ui-delete-balance'.tr(args: [
            account?.name ?? '',
            ledger.money(t.amount.abs(), currency: account?.currency)
          ])
        : 'ui-delete-about'.tr(),
    confirm: 'ui-delete'.tr(),
  );
  if (sure != true || !context.mounted) return false;
  final pair = ledger.pairOf(t);
  final sides = [
    // The side another one points at comes back first.
    for (final side in [t, if (pair != null) pair])
      if (side.pairedTransactionFk == null) side,
    for (final side in [t, if (pair != null) pair])
      if (side.pairedTransactionFk != null) side,
  ];
  final root = Navigator.of(context).context;
  return uiCommit(context, () => deleteWithSides([t]),
      done: 'ui-deleted'.tr(),
      onUndo: () => uiCommit(root, () => restoreDeleted(sides)));
}

/// A correction has no form: it is kept or deleted.
Future<void> askAboutCorrection(BuildContext context, Transaction t) async {
  final ledger = Ledger.read(context);
  final keep = await askUi(
    context,
    title: 'ui-correction'.tr(),
    message: 'ui-correction-about'.tr(args: [
      '${ledger.dayOf(t.dateCreated)}, ${ledger.moneyOf(t)}'
    ]),
    confirm: 'ui-keep'.tr(),
    alternative: 'ui-delete'.tr(),
  );
  if (keep != false || !context.mounted) return;
  final root = Navigator.of(context).context;
  await uiCommit(root, () => deleteWithSides([t]),
      done: 'ui-deleted'.tr(),
      onUndo: () => uiCommit(root, () => restoreDeleted([t])));
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid(
      {super.key, required this.income, required this.onPick, this.except});

  final bool income;
  final String? except;
  final ValueChanged<TransactionCategory> onPick;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final categories = ledger
        .mainCategories(income: income)
        .where((c) => c.categoryPk != except)
        .toList();
    if (categories.isEmpty) {
      return UiAction('ui-new-category'.tr(),
          onTap: () => UiGo.newCategory(context, income: income));
    }
    return UiGrid(children: [
      for (final c in categories)
        () {
          final subs = ledger.subcategoriesOf(c).length;
          return UiTile(
            key: ValueKey(c.categoryPk),
            name: c.name,
            color: ledger.toneOf(c).color,
            picture: UiPicture(
                asset: c.iconName, emoji: c.emojiIconName, size: 38),
            badge: subs == 0 ? null : '$subs',
            badgeLabel:
                subs == 0 ? null : uiCount('ui-subcategories-n', subs),
            onTap: () => onPick(c),
          );
        }(),
    ]);
  }
}

/// The top of a card: what it is, and a tap to choose something else.
class CardHead extends StatelessWidget {
  const CardHead(
      {super.key,
      required this.picture,
      required this.title,
      required this.detail,
      this.onTap});

  final Widget picture;
  final String title, detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final row = Row(children: [
      picture,
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: UiText.style(18, bold: true, height: 1.2)),
            Text(detail,
                style: UiText.style(15,
                    height: 1.2, color: const Color(0xb3000000))),
          ],
        ),
      ),
    ]);
    return onTap == null ? row : UiPress(onTap: onTap, child: row);
  }
}

class BigSumText extends StatelessWidget {
  const BigSumText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text,
            softWrap: false,
            style: UiText.style(50, height: 1.1, tracking: -.04)),
      );
}

/// Small account cards in a row under the big one.
class AccountPicker extends StatelessWidget {
  const AccountPicker({
    super.key,
    required this.selected,
    required this.onPick,
    this.keys,
    this.balanceOf,
  });

  final String selected;
  final ValueChanged<String> onPick;
  final Map<String, GlobalKey>? keys;

  /// What the account will have, when that differs from what it has.
  final double? Function(TransactionWallet)? balanceOf;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Row(children: [
          for (final account in ledger.allAccounts)
            if (account.walletPk == selected ||
                !ledger.archivedWallets.contains(account.walletPk))
              Padding(
                key: keys?.putIfAbsent(account.walletPk, GlobalKey.new),
                padding: const EdgeInsets.only(right: 10),
                child: _card(ledger, account),
              ),
        ]),
      ),
    );
  }

  Widget _card(Ledger ledger, TransactionWallet account) {
    final tone = UiTone.parse(account.colour);
    final on = account.walletPk == selected;
    final after = balanceOf?.call(account);
    return UiPress(
      onTap: () => onPick(account.walletPk),
      selected: on,
      radius: 16,
      child: Container(
        width: 142,
        constraints: const BoxConstraints(minHeight: 90),
        foregroundDecoration: on
            ? const ShapeDecoration(
                shape: RoundedRectangleBorder(
                  side: BorderSide(
                      width: 3,
                      strokeAlign: 3,
                      color: Colors.black),
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
              )
            : null,
        child: CustomPaint(
          painter: RayPainter(tone, radius: 16, strength: .5),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 12, 13, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(account.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: UiText.style(14, color: tone.ink, height: 1.2)),
                const SizedBox(height: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (after != null)
                      Text('ui-becomes'.tr(),
                          style: UiText.style(13,
                              height: 1.2,
                              color: tone.ink.withValues(alpha: .7))),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                          ledger.money(
                              after ?? ledger.balanceOf(account.walletPk),
                              currency: account.currency),
                          style: UiText.style(18,
                              bold: true, color: tone.ink, height: 1.2)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A text field of the sheets. It grows with long text.
class UiField extends StatelessWidget {
  const UiField({
    super.key,
    required this.controller,
    required this.hint,
    this.maxLength,
    this.color = Colors.white,
    this.autofocus = false,
    this.maxLines = 4,
    this.keyboard,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final int? maxLength;
  final int maxLines;
  final Color color;
  final bool autofocus;
  final TextInputType? keyboard;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        minLines: 1,
        maxLines: maxLines,
        maxLength: maxLength,
        keyboardType: keyboard ?? TextInputType.text,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: onSubmitted,
        cursorColor: Colors.black,
        style: UiText.style(17, height: 1.3, color: Colors.black),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: UiText.style(17, height: 1.3, color: UiColors.muted),
          counterText: '',
          filled: true,
          fillColor: color,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(22),
              borderSide: const BorderSide(width: 2)),
        ),
      );
}

/// The main action with a line above it that says what is being waited for.
class DockAction extends StatelessWidget {
  const DockAction(
      {super.key,
      this.message,
      required this.text,
      required this.onTap,
      this.color = UiColors.mint});

  final String? message;
  final String text;
  final VoidCallback? onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (message != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Semantics(
                liveRegion: true,
                child: Text(message!,
                    textAlign: TextAlign.center,
                    style: UiText.style(15, color: Colors.white, height: 1.3)),
              ),
            ),
          UiAction.dock(text, onTap: onTap, color: color),
        ],
      );
}

/// Values before and after, the changed ones on a colour.
class ComparedRows extends StatelessWidget {
  const ComparedRows(this.rows,
      {super.key,
      required this.before,
      required this.after,
      this.color = UiColors.peach});

  final List<(String, String, String)> rows;
  final String before, after;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final caption = UiText.style(14, color: UiColors.muted);
    Widget cell(String text, TextStyle style, {bool changed = false}) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
              decoration: changed
                  ? BoxDecoration(
                      color: color, borderRadius: BorderRadius.circular(9))
                  : null,
              child: Text(text, textAlign: TextAlign.end, style: style),
            ),
          ),
        );
    return Table(
      columnWidths: const {0: FlexColumnWidth(.8)},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(children: [
          const SizedBox.shrink(),
          cell(before, caption),
          cell(after, caption),
        ]),
        for (final (name, a, b) in rows)
          TableRow(children: [
            Text(name, style: UiText.body),
            cell(a, UiText.bodyBold),
            cell(b, UiText.bodyBold, changed: a != b),
          ]),
      ],
    );
  }
}
