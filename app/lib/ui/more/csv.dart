import 'dart:async';
import 'dart:convert';

import 'package:cashew_selfhosted/struct/csvImport.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/more/people.dart';
import 'package:cashew_selfhosted/ui/more/settings.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/util/saveFile.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Loads transactions from a table: first the file, then what its columns
/// hold.
class CsvPage extends StatefulWidget {
  const CsvPage({super.key, this.table});

  /// Already read, in tests.
  final CsvTable? table;

  @override
  State<CsvPage> createState() => _CsvPageState();
}

class _CsvPageState extends State<CsvPage> {
  late CsvTable? _table = widget.table;
  late List<CsvEntry?> _entries = _table?.entries() ?? const [];
  late bool _orderUnclear = _table?.isOrderUnclear ?? false;
  bool _saving = false;

  void _read(VoidCallback change) => setState(() {
        change();
        _entries = _table!.entries();
        _orderUnclear = _table!.isOrderUnclear;
      });

  Future<void> _pick() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
          withData: true,
          type: FileType.custom,
          allowedExtensions: const ['csv', 'tsv', 'txt']);
      final bytes = picked?.files.single.bytes;
      if (bytes == null || !mounted) return;
      final table = CsvTable.read(bytes);
      _read(() => _table = table);
    } on FormatException {
      if (mounted) uiToast(context, 'ui-not-a-table'.tr());
    }
  }

  Future<void> _column(int column) async {
    final kind = await askChoice<CsvKind>(
        context,
        _nameOf(column),
        [for (final kind in CsvKind.values) (kind, kind.key.tr())],
        _table!.kinds[column]);
    if (kind != null && mounted) _read(() => _table!.assign(column, kind));
  }

  Future<void> _order() async {
    final monthFirst = await askChoice<bool>(
        context,
        'ui-date-order'.tr(),
        [(false, 'ui-day-first'.tr()), (true, 'ui-month-first'.tr())],
        _table!.monthFirst);
    if (monthFirst != null && mounted) {
      _read(() => _table!.monthFirst = monthFirst);
    }
  }

  Future<void> _load(List<CsvEntry> entries) async {
    if (_saving) return;
    setState(() => _saving = true);
    final ledger = Ledger.read(context);
    // What a toast is shown from has to outlive this page.
    final root = Navigator.of(context, rootNavigator: true).context;
    var keys = const <String>[];
    final saved = await uiCommit(
      root,
      () async => keys =
          await importCsv(entries, ledger.walletsByPk[ledger.mainWalletPk]!),
      done: uiCount('ui-csv-loaded', entries.length),
      onUndo: () => uiCommit(root, () => database.deleteTransactions(keys)),
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (saved) uiClose(context);
  }

  String _nameOf(int column) {
    final name = _table!.names[column];
    return name.isEmpty ? 'ui-column-n'.tr(args: ['${column + 1}']) : name;
  }

  /// What the first line says in this column, as it was understood.
  String _sample(Ledger ledger, int column) {
    final first = _entries.indexWhere((entry) => entry != null);
    if (first >= 0) {
      final entry = _entries[first]!;
      final read = switch (_table!.kinds[column]) {
        CsvKind.date => DateFormat.yMMMMd(ledger.locale).format(entry.date),
        CsvKind.amount => ledger.money(entry.amount,
            currency: _currencyOf(ledger, entry), plus: true),
        _ => null,
      };
      if (read != null) return read;
    }
    return _table!.rows
        .map((row) => row[column])
        .firstWhere((cell) => cell.isNotEmpty, orElse: () => '—');
  }

  String _currencyOf(Ledger ledger, CsvEntry entry) {
    final name = entry.account.toLowerCase();
    for (final account in ledger.allAccounts) {
      if (account.name.trim().toLowerCase() == name) {
        return ledger.currencyOf(account.walletPk);
      }
    }
    return ledger.mainCurrency;
  }

  @override
  Widget build(BuildContext context) =>
      _table == null ? _start(context) : _columns(context, _table!);

  Widget _start(BuildContext context) => UiLayer(
        title: 'ui-load-csv'.tr(),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          UiBox(children: [
            UiRow(
                leading:
                    const UiIconDisc(asset: 'folder.png', color: UiColors.mint),
                title: 'ui-choose-file'.tr(),
                subtitle: 'ui-csv-format'.tr(),
                onTap: _pick),
            UiRow(
                leading:
                    const UiIconDisc(asset: 'note.png', color: UiColors.peach),
                title: 'ui-csv-example'.tr(),
                onTap: () => saveFile(
                    boxContext: context,
                    dataStore: utf8.encode(csvExample(DateTime.now())),
                    dataString: null,
                    fileName: 'cashew-example.csv',
                    successMessage: 'backup-saved-success'.tr(),
                    errorMessage: 'error-saving'.tr())),
          ]),
          UiExplain('ui-csv-about'.tr()),
        ]),
      );

  Widget _columns(BuildContext context, CsvTable table) {
    final ledger = Ledger.of(context);
    final entries = _entries.nonNulls.toList();
    final skipped = table.isReady ? table.rows.length - entries.length : 0;
    final fresh = csvNewNames(entries, ledger.allAccounts, [
      for (final c in ledger.categoriesByPk.values)
        if (c.mainCategoryPk == null) c
    ]);
    final notes = [
      if (!table.isReady) 'ui-csv-needs'.tr(),
      if (skipped > 0) uiCount('ui-csv-skipped', skipped),
      if (fresh.categories.isNotEmpty)
        'ui-csv-new-categories'.tr(args: [fresh.categories.join(', ')]),
      if (fresh.accounts.isNotEmpty)
        'ui-csv-new-accounts'.tr(args: [
          Ledger.symbolOf(ledger.mainCurrency),
          fresh.accounts.join(', ')
        ]),
    ];
    return UiDraftGuard(
      changed: !_saving,
      builder: (context, back) => UiLayer(
        onBack: back,
        title: 'ui-columns'.tr(),
        dock: UiAction.dock(uiCount('ui-csv-load', entries.length),
            onTap: entries.isEmpty || _saving ? null : () => _load(entries)),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          UiBox(
              title: 'ui-what-is-where'.tr(),
              trailing: uiCount('ui-n-lines', table.rows.length),
              children: [
                for (var i = 0; i < table.kinds.length; i++)
                  UiRow(
                    title: _sample(ledger, i),
                    subtitle: _nameOf(i),
                    trailing: RowValue(table.kinds[i].key.tr()),
                    onTap: () => _column(i),
                  ),
                if (_orderUnclear)
                  UiRow(
                    title: 'ui-date-order'.tr(),
                    trailing: RowValue(
                        (table.monthFirst ? 'ui-month-first' : 'ui-day-first')
                            .tr()),
                    onTap: _order,
                  ),
              ]),
          if (notes.isNotEmpty) UiExplain(notes.join('\n')),
        ]),
      ),
    );
  }
}
