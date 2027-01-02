import 'package:cashew_selfhosted/database/tables.dart';

/// Transactions that can still be brought back. The history itself lives on
/// the server; these are its latest lines.
final List<Transaction> recentlyDeleted = [];

void rememberDeleted(Transaction transaction) {
  if (recentlyDeleted.length >= 50) recentlyDeleted.removeAt(0);
  recentlyDeleted.add(transaction);
}

Transaction? deletedTransaction(String pk) =>
    recentlyDeleted.where((t) => t.transactionPk == pk).firstOrNull;
