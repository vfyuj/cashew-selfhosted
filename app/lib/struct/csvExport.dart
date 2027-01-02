import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:csv/csv.dart';

/// Every paid transaction as a table, with the column names the import knows.
String transactionsCsv(Ledger ledger) => const ListToCsvConverter().convert([
      [
        'account',
        'amount',
        'currency',
        'title',
        'date',
        'income',
        'category name',
        'subcategory name',
        'color',
        'icon',
        'emoji',
        'objective'
      ],
      for (final t in ledger.transactions)
        if (t.paid)
          [
            ledger.walletsByPk[t.walletFk]?.name ?? '',
            t.amount,
            ledger.currencyOf(t.walletFk).toUpperCase(),
            t.name,
            t.dateCreated,
            t.income,
            ledger.categoryOf(t)?.name ?? '',
            ledger.subcategoryOf(t)?.name ?? '',
            ledger.categoryOf(t)?.colour ?? '',
            ledger.categoryOf(t)?.iconName ?? '',
            ledger.categoryOf(t)?.emojiIconName ?? '',
            (ledger.goal(t.objectiveFk) ?? ledger.loanOf(t))?.name ?? '',
          ],
    ]);
