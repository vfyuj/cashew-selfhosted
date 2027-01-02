import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart'
    show balanceCorrectionCategoryPk;
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/loanActions.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show freshTransactions;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart' show LoanLook;
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/record/files.dart';
import 'package:cashew_selfhosted/ui/record/sheets.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// Where a save stands. The form stays open until the server has answered.
enum _Saving { no, sending, noConnection, checking, notSaved }

/// Recording, changing or transferring: a category, a sum, then the form. Every
/// transaction, whatever it is part of, is changed here.
class RecordPage extends StatefulWidget {
  /// Something new. [account] is where it was opened from. With [to] it is a
  /// transfer between the two accounts.
  const RecordPage(
      {super.key, this.account, this.to, this.goal, this.fill, this.type})
      : transaction = null,
        loan = null,
        fromLoan = false,
        between = false;

  /// A transfer from [account], starting with the choice of accounts.
  const RecordPage.between({super.key, this.account})
      : transaction = null,
        to = null,
        goal = null,
        fill = null,
        type = null,
        loan = null,
        fromLoan = false,
        between = true;

  /// What is left of [loan], filled in like its last payment.
  const RecordPage.payment(LoanLine this.loan, {super.key})
      : transaction = null,
        account = null,
        to = null,
        goal = null,
        fill = null,
        type = null,
        fromLoan = true,
        between = false;

  const RecordPage.edit(Transaction this.transaction,
      {super.key, this.fromLoan = false})
      : account = null,
        to = null,
        goal = null,
        fill = null,
        type = null,
        loan = null,
        between = false;

  /// What is already known about it, from a link that opened the form.
  final void Function(RecordDraft draft)? fill;

  /// Something towards this goal.
  final Objective? goal;
  final LoanLine? loan;

  /// Opened from the loan itself, so there is no need to offer the way to it.
  final bool fromLoan;
  final TransactionSpecialType? type;

  final bool between;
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

  /// The choice was opened from the form, so leaving it goes back there.
  bool _overForm = false;

  /// The answer about the other side of a transfer, for trying again too.
  bool _both = false;

  @override
  void initState() {
    super.initState();
    final ledger = Ledger.read(context);
    if (widget.transaction != null) {
      draft = RecordDraft.edit(ledger, widget.transaction!);
      _storedFiles = draft.files.toSet();
      _choosing = false;
    } else if (widget.loan != null) {
      draft = _payment(ledger, widget.loan!);
      _choosing = draft.categoryPk == null;
    } else {
      final account = widget.account ?? ledger.mainWalletPk;
      draft = RecordDraft(
        kind: widget.goal?.income == true
            // Most often money is put aside on an account of its own.
            ? ledger.accounts.length > 1
                ? RecordKind.transfer
                : RecordKind.income
            : widget.to == null && !widget.between
                ? RecordKind.expense
                : RecordKind.transfer,
        walletPk: account,
        toWalletPk: widget.to ??
            ledger.accounts
                .where((w) => w.walletPk != account)
                .firstOrNull
                ?.walletPk,
        date: _now(ledger),
      )
        ..goalPk = widget.goal?.objectivePk
        ..setType(widget.type);
      widget.fill?.call(draft);
      _choosing = widget.to == null && draft.categoryPk == null;
      if (!_choosing) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _amount());
      }
    }
    _tab = draft.kind;
    _title = TextEditingController(text: draft.title)
      ..addListener(() => draft.title = _title.text);
    WidgetsBinding.instance.addPostFrameCallback((_) => _showAccount());
  }

  static RecordDraft _payment(Ledger ledger, LoanLine line) {
    final records = ledger.transactions
        .where((t) => t.objectiveLoanFk == line.key || t == line.single);
    final last = records.where((t) => t.income == line.lent).firstOrNull;
    final used = (last ?? records.firstOrNull)?.walletFk;
    final account = used == null || ledger.archivedWallets.contains(used)
        ? ledger.mainWalletPk
        : used;
    bool usable(String? pk) =>
        ledger.categoriesByPk[pk] != null &&
        !ledger.archivedCategories.containsKey(pk);
    final draft = RecordDraft(
      kind: line.lent ? RecordKind.income : RecordKind.expense,
      walletPk: account,
      date: _now(ledger),
    )
      ..setLoan(pk: line.key)
      ..directionChosen = true
      ..splits =
          line.single == null ? null : (line.single!, line.nameIn(ledger));
    if (last != null && usable(last.categoryFk)) {
      draft
        ..categoryPk = last.categoryFk
        ..subcategoryPk =
            usable(last.subCategoryFk) ? last.subCategoryFk : null;
    }
    return draft
      ..input = CalculatorInput.of(
          ledger.convert(line.left, line.currency, ledger.currencyOf(account)),
          decimals: draft.inputDigits(ledger))
      ..markFilled();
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
    if (card == null) return;
    // Only the row of accounts moves; the form stays at its top.
    Scrollable.of(card)
        .position
        .ensureVisible(card.findRenderObject()!, alignment: .5);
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
      draft.setCategory(category, sub, income: _tab == RecordKind.income);
      _choosing = false;
    });
    _afterChoice();
  }

  void _pickTransfer() {
    setState(() {
      if (!draft.isTransfer) {
        draft
          ..categoryPk = null
          ..subcategoryPk = null;
      }
      draft
        ..kind = RecordKind.transfer
        ..setLoan();
      if (!draft.types.contains(draft.type)) {
        draft.setType(draft.repeats ? TransactionSpecialType.repetitive : null);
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
    if (day == null || !mounted) return;
    setState(() => draft.setDate(day, Ledger.read(context).now));
  }

  Future<void> _open(
      Future<void> Function(BuildContext, RecordDraft) sheet) async {
    await sheet(context, draft);
    if (mounted) setState(() {});
  }

  /// A new transfer may count as spending.
  Future<void> _transferCategory() async {
    final picked =
        await pickTransferCategory(context, chosen: draft.categoryPk != null);
    if (picked == null || !mounted) return;
    setState(() {
      draft
        ..categoryPk = picked.$1
        ..subcategoryPk = picked.$2;
    });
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
    final startsInForm = draft.isEdit ||
        widget.to != null ||
        widget.loan != null && draft.categoryPk != null;
    if (!_choosing && !startsInForm) {
      return setState(() {
        _overForm = false;
        _choosing = true;
        _tab = draft.kind;
      });
    }
    if (_choosing && (startsInForm || _overForm))
      return setState(() => _choosing = false);
    if (draft.isChanged && _saving != _Saving.checking) {
      if (await askToDrop(context) != false || !mounted) return;
      _dropFiles();
    }
    uiClose(context);
  }

  void _dropFiles() =>
      deleteUnusedFiles(draft.files.toSet().difference(_storedFiles));

  // --- Saving ----------------------------------------------------------------

  Future<void> _save() async {
    if (_saving == _Saving.sending || _saving == _Saving.checking) return;
    final change = draft.otherChange(Ledger.read(context));
    if (change != null) {
      final both = await _askAboutOther(change.$1, change.$2);
      if (both == null || !mounted) return;
      _both = both;
    } else {
      _both = false;
    }
    await _write();
  }

  /// The sides of a transfer may differ by a fee, a rate or a day, so the other
  /// one is never changed silently. Null: back to the form.
  Future<bool?> _askAboutOther(Transaction now, Transaction after) {
    final ledger = Ledger.read(context);
    String category(Transaction t) =>
        (ledger.subcategoryOf(t) ?? ledger.categoryOf(t))?.name ?? '';
    return showUiSheet<bool>(
      context,
      title: 'ui-both-sides-q'.tr(),
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            child: Text(
                'ui-other-side'
                    .tr(args: [ledger.walletsByPk[after.walletFk]?.name ?? '']),
                textAlign: TextAlign.center,
                style: UiText.body),
          ),
          ComparedRows([
            for (final (name, before, then) in [
              ('ui-amount'.tr(), ledger.moneyOf(now), ledger.moneyOf(after)),
              (
                'ui-date'.tr(),
                ledger.dayOf(now.dateCreated),
                ledger.dayOf(after.dateCreated)
              ),
              ('ui-category'.tr(), category(now), category(after)),
            ])
              if (before != then) (name, before, then),
          ], before: 'ui-now'.tr(), after: 'ui-after'.tr(), color: _color),
          const SizedBox(height: 20),
          UiAction('ui-change-both'.tr(),
              onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 4),
          UiQuietAction('ui-only-this'.tr(),
              onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
  }

  Future<void> _write() async {
    final ledger = Ledger.read(context);
    setState(() => _saving = _Saving.sending);
    try {
      _saved(await draft.save(ledger, both: _both));
    } on WriteNotSent {
      _stay(_Saving.noConnection);
    } on WriteLost catch (failure) {
      _stay(_Saving.checking);
      final saved = await failure.saved;
      if (!mounted) return;
      if (saved) {
        uiToast(context, 'ui-was-saved'.tr());
        _saved({
          for (final row in draft.rows(ledger, both: _both)) row.transactionPk
        });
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
    final mine = draft.rows(ledger, both: _both).last;
    final key = mine.transactionPk;
    final now = failure.rows
        .where((r) => r['id'] == key)
        .map((r) => r['row'] as Map<String, dynamic>?)
        .firstOrNull;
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
    if (!keep) return _write();
    _dropFiles();
    uiClose(context);
  }

  static DateTime? _dateOf(Object? stored) => stored is num
      ? DateTime.fromMillisecondsSinceEpoch(stored.toInt() * 1000)
      : DateTime.tryParse('$stored');

  // --- Actions of a stored transaction ---------------------------------------

  Future<void> _undoPayment(Transaction t) async {
    final sure = await askUi(context,
        title: 'ui-undo-payment-q'.tr(),
        message: 'ui-undo-payment-about'.tr(),
        confirm: 'ui-undo-payment'.tr());
    if (sure != true || !mounted) return;
    if (await uiCommit(context, () => undoPayment(t),
            done: 'ui-payment-undone'.tr()) &&
        mounted) uiClose(context);
  }

  Future<void> _delete(Transaction t) async {
    if (await deleteTransaction(context, t) && mounted) {
      uiClose(context);
    }
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) => UiUnsaved(
        changed: () => draft.isChanged && _saving != _Saving.checking,
        busy: () => _saving == _Saving.sending,
        onDrop: _dropFiles,
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: AbsorbPointer(
            absorbing: _saving == _Saving.sending,
            child: _choosing ? _chooser(context) : _form(context),
          ),
        ),
      );

  Widget _chooser(BuildContext context) {
    final ledger = Ledger.of(context);
    final kinds = _kinds(ledger);
    return UiLayer(
      white: true,
      onBack: _back,
      title: (_tab == RecordKind.transfer
              ? 'ui-between-accounts'
              : 'ui-choose-category')
          .tr(),
      dock: UiSegments(
        labels: [for (final kind in kinds) _kindName(kind)],
        index: kinds.indexOf(_tab),
        color: _colorOf(_tab),
        onChanged: (i) => setState(() {
          _tab = kinds[i];
          // Chosen here by hand, so the category brings it again.
          if (!_directionIsFixed(ledger)) draft.directionChosen = false;
        }),
      ),
      child: _tab == RecordKind.transfer
          ? _accounts(ledger)
          : CategoryGrid(
              income: _tab == RecordKind.income,
              corrections: true,
              onPick: _pickCategory),
    );
  }

  /// Another category must not turn around money of a loan, of a transfer or of
  /// a corrected balance.
  bool _directionIsFixed(Ledger ledger) =>
      draft.inLoan ||
      draft.pair != null ||
      draft.original != null && ledger.isCorrection(draft.original!);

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
            onTap: () => setState(
                () => draft.setAccounts(ledger, from: draft.toWalletPk)),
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
        if (draft.original case final t?) ...[
          if (!widget.fromLoan && ledger.loanOf(t) != null)
            UiRare(Icons.person_rounded,
                text: 'ui-to-loan'.tr(),
                label: 'ui-to-loan'.tr(),
                onTap: () => UiGo.loan(context, t.objectiveLoanFk!)),
          if (t.paid && isRepeating(t))
            UiRare(Icons.undo_rounded,
                label: 'ui-undo-payment'.tr(), onTap: () => _undoPayment(t)),
          UiRare(Icons.delete_outline_rounded,
              label: 'ui-delete'.tr(), onTap: () => _delete(t)),
        ],
      ],
      dock: _dock(ledger),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: () {
              final kinds = _kinds(ledger);
              return UiSegments(
                light: true,
                labels: [for (final kind in kinds) _kindName(kind)],
                index: kinds.indexOf(draft.kind),
                color: _color,
                onChanged: (i) => _setKind(ledger, kinds[i]),
              );
            }(),
          ),
          _face(ledger),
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
    final row = draft.rows(ledger).last;
    final old = draft.original;
    if (!row.paid) return null;
    return ledger.balanceOf(account.walletPk) +
        row.amount -
        (old != null && old.paid && old.walletFk == account.walletPk
            ? old.amount
            : 0);
  }

  void _toCategories() => setState(() {
        _choosing = _overForm = true;
        // The list the category is in; the direction can differ from it.
        final category = Ledger.read(context).categoriesByPk[draft.categoryPk];
        _tab = draft.isTransfer ||
                category == null ||
                draft.categoryPk == balanceCorrectionCategoryPk
            ? draft.kind
            : category.income
                ? RecordKind.income
                : RecordKind.expense;
      });

  Widget _face(Ledger ledger) {
    final category = ledger.categoriesByPk[draft.categoryPk];
    final sub = ledger.categoriesByPk[draft.subcategoryPk];
    final transfer = draft.isTransfer;
    String account(String? pk) => ledger.walletsByPk[pk]?.name ?? '';
    final amount = draft.amount(ledger);
    return RecordFace(
      picture: transfer
          ? const UiIconDisc(
              icon: Icons.swap_vert_rounded, color: UiColors.lilac, size: 50)
          : CategoryDisc(sub ?? category, size: 50),
      title: transfer
          ? '${account(draft.walletPk)} → ${account(draft.toWalletPk)}'
          : category?.name ?? '',
      detail: transfer
          ? 'ui-transfer'.tr()
          : sub?.name ??
              (draft.pair == null
                  ? 'ui-category'.tr()
                  : '${draft.isIncome ? '←' : '→'} ${account(draft.pair!.walletFk)}'),
      onHead: _toCategories,
      sum: ledger.money(amount, currency: draft.typedCurrency(ledger)),
      empty: amount <= 0,
      onSum: _amount,
      under: transfer && amount > 0
          ? OtherSum(draft,
              color: Colors.white, onTap: () => _amount(other: true))
          : transfer
              ? null
              : InMain(amount, draft.typedCurrency(ledger)),
      tags: _tags(ledger),
    );
  }

  static String _kindName(RecordKind kind) => switch (kind) {
        RecordKind.expense => 'ui-expense',
        RecordKind.income => 'ui-income-one',
        RecordKind.transfer => 'ui-transfer',
      }
          .tr();

  /// What is recorded: a stored one only changes its direction.
  List<RecordKind> _kinds(Ledger ledger) => [
        RecordKind.expense,
        RecordKind.income,
        if (!draft.isEdit && !draft.inLoan && ledger.accounts.length > 1)
          RecordKind.transfer,
      ];

  /// Everything typed so far stays.
  Future<void> _setKind(Ledger ledger, RecordKind kind) async {
    if (draft.pair case final pair?) {
      // Turning it back to what is stored needs no warning.
      if ((kind == RecordKind.income) != draft.original!.income &&
          !await _askToTurn(ledger, pair)) return;
      if (!mounted) return;
    }
    setState(() {
      if (kind == RecordKind.transfer) {
        _choosing = _overForm = true;
        _tab = kind;
        return;
      }
      if (draft.isTransfer) draft.leaveTransfer(ledger);
      final chosen = draft.categoryPk != null;
      draft.setIncome(kind == RecordKind.income, chosen: chosen);
      if (!chosen) {
        _choosing = true;
        _tab = kind;
      }
    });
  }

  /// A transfer leaves one account and reaches the other, so one side cannot be
  /// turned around alone.
  Future<bool> _askToTurn(Ledger ledger, Transaction pair) async {
    final mine = ledger.walletsByPk[draft.walletPk]?.name ?? '';
    final other = ledger.walletsByPk[pair.walletFk]?.name ?? '';
    return await askUi(context,
            title: 'ui-turn-transfer-q'.tr(),
            message: 'ui-turn-transfer-about'
                .tr(args: draft.isIncome ? [mine, other] : [other, mine]),
            confirm: 'ui-change-both'.tr()) ==
        true;
  }

  /// What is chosen is white, what is not is only an outline.
  List<Widget> _tags(Ledger ledger) {
    Widget tag(IconData icon, String text, VoidCallback onTap,
            {bool on = true}) =>
        UiChip(text, icon: icon, color: Colors.white, empty: !on, onTap: onTap);
    final goal = ledger.goal(draft.goalPk);
    final files = draft.files.length;
    final category =
        ledger.categoriesByPk[draft.subcategoryPk ?? draft.categoryPk];
    return [
      if (draft.isTransfer)
        tag(Icons.category_rounded, category?.name ?? 'ui-category'.tr(),
            _transferCategory,
            on: category != null),
      tag(Icons.calendar_today_rounded, ledger.dayOf(draft.date), _date),
      tag(
          Icons.repeat_rounded,
          draft.repeats ? draft.every.label : typeName(draft.type),
          () => _open(editType),
          on: draft.type != null),
      if (!draft.inLoan && openGoals(ledger, draft).isNotEmpty)
        tag(Icons.flag_rounded, goal?.name ?? 'ui-goal'.tr(),
            () => _open(editGoal),
            on: goal != null),
      if (!draft.isTransfer)
        tag(
            Icons.person_rounded,
            draft.newLoanName ??
                ledger.goal(draft.loanPk)?.name ??
                draft.splits?.$2 ??
                'ui-loan'.tr(),
            () => _open(editLoan),
            on: draft.inLoan),
      tag(
          Icons.attach_file_rounded,
          files == 0
              ? 'ui-attachment'.tr()
              : uiCount('ui-attachments-n', files),
          _files,
          on: files > 0),
    ];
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
            : (draft.isTransfer && !draft.isEdit ? 'ui-do-transfer' : 'ui-save')
                .tr(),
      },
      onTap: _saving == _Saving.sending || _saving == _Saving.checking
          ? null
          : ready
              ? _save
              : _amount,
    );
  }
}

/// Deletes after a question and offers to take it back. A transfer that has
/// happened may lose one side only; a planned one goes whole.
Future<bool> deleteTransaction(BuildContext context, Transaction t) async {
  final ledger = Ledger.read(context);
  final account = ledger.walletsByPk[t.walletFk];
  final pair = ledger.pairOf(t);
  final asksSides = pair != null && t.paid && pair.paid;
  // A loan without a sum of its own is its records. Without the last one there
  // is no loan.
  final loan = ledger.loanOf(t);
  final emptied = loan != null &&
          loan.amount == 0 &&
          !ledger.transactions.any((x) =>
              x.objectiveLoanFk == loan.objectivePk &&
              x.transactionPk != t.transactionPk)
      ? loan
      : null;
  // True: everything. False for a transfer: only this side.
  final sure = asksSides
      ? await askUi(
          context,
          title: 'ui-delete-sides-q'.tr(),
          message: (ledger.isCorrection(pair)
                  ? 'ui-delete-sides-about'
                  : 'ui-delete-sides-category')
              .tr(args: [
            account?.name ?? '',
            ledger.walletsByPk[pair.walletFk]?.name ?? '',
            if (!ledger.isCorrection(pair)) ledger.categoryOf(pair)?.name ?? '',
          ]),
          confirm: 'ui-delete-both'.tr(),
          alternative: 'ui-only-this'.tr(),
        )
      : await askUi(
          context,
          title: 'ui-delete-one'.tr(args: [ledger.titleOf(t)]),
          message: [
            t.paid
                ? 'ui-delete-balance'.tr(args: [
                    account?.name ?? '',
                    ledger.money(t.amount.abs(), currency: account?.currency)
                  ])
                : 'ui-delete-about'.tr(),
            if (emptied != null)
              'ui-delete-last-record'.tr(args: [emptied.name]),
          ].join(' '),
          confirm: 'ui-delete'.tr(),
        );
  if (sure == null || !sure && !asksSides || !context.mounted) return false;
  final sides = [
    // The side another one points at comes back first.
    for (final side in [t, if (pair != null) pair])
      if (side.pairedTransactionFk == null) side,
    for (final side in [t, if (pair != null) pair])
      if (side.pairedTransactionFk != null) side,
  ];
  final root = Navigator.of(context).context;
  return uiCommit(
      context,
      () => database.transaction(() async {
            await (sure ? deleteWithSides([t]) : deleteOneSide(t));
            if (emptied != null) await database.deleteObjective(emptied);
          }),
      done: 'ui-deleted'.tr(),
      onUndo: () => uiCommit(
          root,
          () => database.transaction(() async {
                if (emptied != null) {
                  await saveObjective(emptied, isNew: true);
                }
                await restoreDeleted(sides);
              })));
}

class CategoryGrid extends StatelessWidget {
  const CategoryGrid(
      {super.key,
      required this.income,
      required this.onPick,
      this.except,
      this.corrections = false});

  final bool income;

  /// Offers the category of transfers and corrections too, as the last one.
  final bool corrections;
  final String? except;
  final ValueChanged<TransactionCategory> onPick;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final categories = ledger
        .mainCategories(income: income)
        .where((c) => c.categoryPk != except)
        .toList();
    final correction = corrections ? ledger.correctionCategory : null;
    if (categories.isEmpty && correction == null) {
      return UiAction('ui-new-category'.tr(),
          onTap: () => UiGo.newCategory(context, income: income));
    }
    return UiGrid(children: [
      for (final c in [...categories, if (correction != null) correction])
        () {
          final subs = ledger.subcategoriesOf(c).length;
          return UiTile(
            key: ValueKey(c.categoryPk),
            name: c.name,
            color: ledger.toneOf(c).color,
            picture:
                UiPicture(asset: c.iconName, emoji: c.emojiIconName, size: 38),
            badge: subs == 0 ? null : '$subs',
            badgeLabel: subs == 0 ? null : uiCount('ui-subcategories-n', subs),
            onTap: () => onPick(c),
          );
        }(),
    ]);
  }
}

/// The top of a form about one record: what it is, how much, and its tags.
class RecordFace extends StatelessWidget {
  const RecordFace({
    super.key,
    required this.picture,
    required this.title,
    required this.detail,
    this.onHead,
    required this.sum,
    this.empty = false,
    required this.onSum,
    this.under,
    required this.tags,
  });

  final Widget picture;
  final String title, detail, sum;
  final bool empty;
  final VoidCallback? onHead;
  final VoidCallback onSum;

  /// A second sum below the first.
  final Widget? under;
  final List<Widget> tags;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CardHead(
                picture: picture, title: title, detail: detail, onTap: onHead),
            const SizedBox(height: 20),
            UiPress(
              onTap: onSum,
              label: '${'ui-amount'.tr()}: $sum',
              child: Opacity(opacity: empty ? .35 : 1, child: BigSumText(sum)),
            ),
            if (under != null) ...[const SizedBox(height: 8), under!],
            const SizedBox(height: 20),
            Wrap(spacing: 6, runSpacing: 6, children: tags),
          ],
        ),
      );
}

/// What a record or a card is about, and a tap to choose something else.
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
    this.inset = 16,
  });

  final double inset;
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
      padding: EdgeInsets.symmetric(horizontal: inset, vertical: 12),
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
    final tone = ledger.accountTone(account);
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
                  side:
                      BorderSide(width: 3, strokeAlign: 3, color: Colors.black),
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                ),
              )
            : null,
        child: CustomPaint(
          // The white sum of a dark card lies on the light ray.
          painter: RayPainter(tone,
              radius: 16, strength: tone.ink == Colors.white ? .35 : .5),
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
