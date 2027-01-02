import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/pages/activityPage.dart'
    show getTransactionFromRecentlyDeleted;
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// One thing that happened: a transaction written, or deleted with its pair.
class LogLine {
  const LogLine(this.time, this.transaction, [this.deleted = const []]);

  final DateTime time;
  final Transaction transaction;

  /// Everything that comes back together. Empty for a transaction that exists.
  final List<Transaction> deleted;
}

/// The latest changes, the newest first. A transfer is one line.
List<LogLine> logLines(Ledger ledger, Map<String, DateTime> removedAt,
    Transaction? Function(String pk) removed,
    {int limit = 50}) {
  final lines = <LogLine>[
    for (final t in ledger.transactions)
      if (t.dateTimeModified != null &&
          !(ledger.pairOf(t) != null && t.amount > 0))
        LogLine(t.dateTimeModified!, t)
  ];
  final gone = {
    for (final pk in removedAt.keys)
      if (ledger.transaction(pk) == null && removed(pk) != null)
        pk: removed(pk)!
  };
  final seen = <String>{};
  for (final MapEntry(key: pk, value: t) in gone.entries) {
    final pair = gone.values
        .where((o) =>
            o.pairedTransactionFk == pk ||
            t.pairedTransactionFk == o.transactionPk)
        .firstOrNull;
    final sides = [t, if (pair != null) pair]
      ..sort((a, b) => a.amount.compareTo(b.amount));
    if (seen.contains(pk)) continue;
    seen.addAll(sides.map((s) => s.transactionPk));
    lines.add(LogLine(removedAt[pk]!, sides.first, sides));
  }
  lines.sort((a, b) => b.time.compareTo(a.time));
  return lines.take(limit).toList();
}

class LogPage extends StatefulWidget {
  const LogPage({super.key, this.removedAt});

  /// Another one only in tests.
  final Stream<Map<String, DateTime>>? removedAt;

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  late final _removedAt = widget.removedAt ??
      (database.select(database.deleteLogs)
            ..where((l) => l.type.equalsValue(DeleteLogType.Transaction)))
          .watch()
          .map((rows) =>
              {for (final row in rows) row.entryPk: row.dateTimeModified});

  Future<void> _return(LogLine line) async {
    final ledger = Ledger.read(context);
    // Its account or category may have been deleted after it.
    if (line.deleted.any((t) =>
        ledger.walletsByPk[t.walletFk] == null ||
        ledger.categoriesByPk[t.categoryFk] == null)) {
      uiToast(context, 'ui-no-place-to-return'.tr());
      return;
    }
    await uiCommit(
        context,
        () => restoreDeleted([
              for (final t in line.deleted)
                ledger.categoriesByPk[t.subCategoryFk] == null
                    ? t.copyWith(subCategoryFk: const Value(null))
                    : t
            ]),
        done: 'ui-returned'.tr());
  }

  @override
  Widget build(BuildContext context) => StreamBuilder(
        stream: _removedAt,
        builder: (context, snapshot) {
          final ledger = Ledger.of(context);
          final lines = logLines(ledger, snapshot.data ?? const {},
              getTransactionFromRecentlyDeleted);
          return UiLayer(
            title: 'ui-log'.tr(),
            child: lines.isEmpty
                ? UiNothing('ui-log-empty'.tr())
                : UiBox(children: [
                    for (final line in lines)
                      UiRow(
                        key: ValueKey((
                          line.transaction.transactionPk,
                          line.deleted.isEmpty
                        )),
                        leading: TransactionDisc(line.transaction),
                        title: ledger.titleOf(line.transaction),
                        subtitle: [
                          (line.deleted.isEmpty ? 'ui-recorded' : 'ui-deleted')
                              .tr(),
                          ledger.dayInside(line.time),
                          DateFormat.Hm(ledger.locale).format(line.time),
                        ].join(', '),
                        trailing: line.deleted.isEmpty
                            ? Text(ledger.moneyOf(line.transaction),
                                style: UiText.bodyBold)
                            : UiChip('ui-return'.tr(),
                                onTap: () => _return(line)),
                        onTap: line.deleted.isEmpty
                            ? () => UiGo.transaction(context, line.transaction)
                            : null,
                      ),
                  ]),
          );
        },
      );
}
