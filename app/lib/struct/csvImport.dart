import 'dart:convert';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/commonDateFormats.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:csv/csv.dart';
import 'package:drift/drift.dart' show Value;
import 'package:intl/intl.dart';

/// What a column of a table can hold.
enum CsvKind {
  date('date', ['date', 'formatteddate', 'date created', 'datecreated']),
  amount('ui-amount', ['amount']),
  category('ui-category', ['category', 'category name', 'categoryname']),
  subcategory('ui-subcategory', ['subcategory', 'subcategory name']),
  title('ui-name', ['title', 'name', 'description']),
  account('ui-account', ['account', 'wallet', 'account name', 'accountname']),
  none('ui-not-taken', []);

  const CsvKind(this.key, this.headers);
  final String key;

  /// The column names that say so by themselves.
  final List<String> headers;
}

/// A line of the table as the ledger would hold it.
typedef CsvEntry = ({
  DateTime date,
  double amount,
  String category,
  String subcategory,
  String title,
  String account,
});

/// A table being loaded: its cells, and what each column holds.
class CsvTable {
  CsvTable._(this.names, this.rows, this.kinds, this._signs);

  /// Reads [bytes]. Throws a [FormatException] when there is no table in them.
  factory CsvTable.read(List<int> bytes) {
    var text = utf8.decode(bytes);
    if (text.startsWith('\uFEFF')) text = text.substring(1);
    text = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    // The mark that cuts the lines into the most columns.
    var cells = <List<String>>[];
    for (final mark in const [',', ';', '\t']) {
      final cut = CsvToListConverter(
              fieldDelimiter: mark, eol: '\n', shouldParseNumbers: false)
          .convert<dynamic>(text)
          .map((row) => [for (final cell in row) '$cell'.trim()])
          .where((row) => row.where((cell) => cell.isNotEmpty).length > 1)
          .toList();
      if (_cellCount(cut) > _cellCount(cells)) cells = cut;
    }
    if (cells.isEmpty) throw const FormatException('no table');
    final width =
        cells.map((row) => row.length).reduce((a, b) => a > b ? a : b);
    for (final row in cells) {
      row.addAll(List.filled(width - row.length, ''));
    }
    final found = [for (final name in cells.first) _kindOf(name)];
    final hasNames = found.any((kind) => kind != CsvKind.none) ||
        cells.first.every((cell) => csvAmount(cell, ',') == null);
    if (hasNames && cells.length < 2) throw const FormatException('no lines');
    final kinds = List.filled(width, CsvKind.none);
    for (final (i, kind) in found.indexed) {
      if (!kinds.contains(kind)) kinds[i] = kind;
    }
    return CsvTable._(
      hasNames ? cells.first : List.filled(width, ''),
      hasNames ? cells.sublist(1) : cells,
      kinds,
      // Some banks write every sum without a sign and say "debit" beside it.
      cells.first
          .indexWhere((name) => name.toLowerCase() == 'transaction type'),
    );
  }

  final List<String> names;
  final List<List<String>> rows;
  final List<CsvKind> kinds;
  final int _signs;

  /// 03/04 is the fourth of March.
  bool monthFirst = false;

  static int _cellCount(List<List<String>> rows) =>
      rows.fold(0, (sum, row) => sum + row.length);

  static CsvKind _kindOf(String name) => CsvKind.values.firstWhere(
      (kind) => kind.headers.contains(name.toLowerCase()),
      orElse: () => CsvKind.none);

  int _at(CsvKind kind) => kinds.indexOf(kind);

  List<String> _column(CsvKind kind) =>
      [for (final row in rows) row[_at(kind)]];

  /// One column holds one thing, so the other one gives it up.
  void assign(int column, CsvKind kind) {
    final old = _at(kind);
    if (kind != CsvKind.none && old >= 0) kinds[old] = CsvKind.none;
    kinds[column] = kind;
  }

  bool get isReady => const [CsvKind.date, CsvKind.amount, CsvKind.category]
      .every(kinds.contains);

  /// Whether the dates can be read both ways.
  bool get isOrderUnclear {
    if (!kinds.contains(CsvKind.date)) return false;
    final column = _column(CsvKind.date);
    final day = csvDates(column, monthFirst: false);
    final month = csvDates(column, monthFirst: true);
    return [for (final text in column) day[text] != month[text]].contains(true);
  }

  /// A row of the table for each entry; null where it could not be read.
  List<CsvEntry?> entries() {
    if (!isReady) return const [];
    final dates = csvDates(_column(CsvKind.date), monthFirst: monthFirst);
    final mark = csvDecimalMark(_column(CsvKind.amount));
    String cell(List<String> row, CsvKind kind) =>
        _at(kind) < 0 ? '' : row[_at(kind)];
    return [
      for (final row in rows)
        if ((
          dates[cell(row, CsvKind.date)],
          csvAmount(cell(row, CsvKind.amount), mark),
          cell(row, CsvKind.category)
        )
            case (final date?, final amount?, final category)
            when category.isNotEmpty)
          (
            date: date,
            amount: switch (_signs < 0 ? '' : row[_signs].toLowerCase()) {
              'debit' => -amount.abs(),
              'credit' => amount.abs(),
              _ => amount,
            },
            category: category,
            subcategory: cell(row, CsvKind.subcategory),
            title: cell(row, CsvKind.title),
            account: cell(row, CsvKind.account),
          )
        else
          null,
    ];
  }
}

/// The mark before the cents in this column. "1,234" alone is a thousand.
String csvDecimalMark(Iterable<String> sums) {
  for (final sum in sums) {
    final tail = RegExp(r'([.,])(\d+)\D*$').firstMatch(sum);
    if (tail == null) continue;
    final mark = tail[1]!, before = sum.substring(0, tail.start);
    if (tail[2]!.length != 3 || before.contains(mark == ',' ? '.' : ',')) {
      return mark;
    }
    if (before.contains(mark)) return mark == ',' ? '.' : ',';
  }
  return '.';
}

/// "−1 234,50 €" and "(1,234.50)" are both minus 1234.5.
double? csvAmount(String text, String mark) {
  final digits = text
      .replaceAll(mark == ',' ? '.' : ',', '')
      .replaceAll(RegExp("[\\s\u00a0\u202f'’]"), '')
      .replaceAll(mark, '.');
  final numbers = RegExp(r'\d+(\.\d+)?|\.\d+').allMatches(digits).toList();
  if (numbers.length != 1) return null;
  final value = double.parse(numbers.single[0]!);
  final isMinus = text.trim().startsWith('(') ||
      text.contains(RegExp('[-\u2010-\u2015\u2212\u2043]'));
  return isMinus ? -value : value;
}

/// Reads dates with the one format that suits most of them, so that no two
/// lines of a table are read differently.
Map<String, DateTime> csvDates(Iterable<String> column,
    {required bool monthFirst}) {
  final texts = {
    for (final text in column)
      if (text.isNotEmpty) text
  };
  DateTime? sane(DateTime? date) => date == null ||
          date.year < 1950 ||
          date.year > 2150
      ? null
      // The clock of the file, whatever its zone.
      : DateTime(
          date.year, date.month, date.day, date.hour, date.minute, date.second);
  Map<String, DateTime> read(DateTime? Function(String) parse) => {
        for (final text in texts)
          if (sane(parse(text)) case final date?) text: date
      };

  var best = read(DateTime.tryParse);
  if (best.length == texts.length) return best;
  bool startsWithMonth(String format) =>
      format.indexOf('M') < format.indexOf('d') &&
      format.indexOf('y') > format.indexOf('M');
  final all = {
    for (final format in getCommonDateFormats()) ...[
      format,
      // "15.01.27", and the same without the clock.
      if (format.endsWith('.yyyy') || format.endsWith('/yyyy'))
        format.replaceFirst('yyyy', 'yy'),
    ],
    'd MMM yyyy',
    'd MMMM yyyy',
    'dd/MM/yyyy HH:mm:ss',
    'dd.MM.yyyy HH:mm',
    'MM/dd/yyyy HH:mm',
  };
  for (final format in [
    ...all.where((f) => startsWithMonth(f) == monthFirst),
    ...all.where((f) => startsWithMonth(f) != monthFirst),
  ]) {
    final parser = DateFormat(format, 'en');
    final isShort = !format.contains('yyyy');
    final next = read((text) {
      final date = parser.tryParseStrict(text);
      return date != null && isShort && date.year < 100
          ? DateTime(date.year + 2000, date.month, date.day, date.hour,
              date.minute, date.second)
          : date;
    });
    if (next.length > best.length) best = next;
    if (best.length == texts.length) break;
  }
  return best;
}

String _plain(String name) => name.trim().toLowerCase();

/// The category called [name], rather one of the same direction.
TransactionCategory? csvCategory(
    Iterable<TransactionCategory> among, String name, bool income) {
  final same = [
    for (final c in among)
      if (_plain(c.name) == _plain(name)) c
  ];
  return same.where((c) => c.income == income).firstOrNull ?? same.firstOrNull;
}

/// The names in [entries] the household does not have yet.
({Set<String> accounts, Set<String> categories}) csvNewNames(
    Iterable<CsvEntry> entries,
    Iterable<TransactionWallet> accounts,
    Iterable<TransactionCategory> mains) {
  final known = {for (final a in accounts) _plain(a.name)};
  final knownCategories = {for (final c in mains) _plain(c.name)};
  return (
    accounts: {
      for (final e in entries)
        if (e.account.isNotEmpty && !known.contains(_plain(e.account)))
          e.account
    },
    categories: {
      for (final e in entries)
        if (!knownCategories.contains(_plain(e.category))) e.category
    },
  );
}

/// Saves [entries] as one command and returns the keys of the transactions.
/// Lines without an account go to [account].
Future<List<String>> importCsv(
    List<CsvEntry> entries, TransactionWallet account) async {
  final keys = <String>[], now = DateTime.now();
  await database.transaction(() async {
    final accounts = [...await database.getAllWallets()];
    final categories = [
      ...await database.getAllCategories(includeSubCategories: true)
    ];

    Future<TransactionCategory> category(String name, bool income,
        [TransactionCategory? main]) async {
      final among = [
        for (final c in categories)
          if (c.mainCategoryPk == main?.categoryPk) c
      ];
      final found = csvCategory(among, name, income);
      if (found != null) return found;
      final made = TransactionCategory(
        categoryPk: uuid.v4(),
        name: name.trim(),
        dateCreated: now,
        order: among.length,
        income: main?.income ?? income,
        iconName: 'image.png',
        mainCategoryPk: main?.categoryPk,
        methodAdded: MethodAdded.csv,
      );
      await database.createOrUpdateCategory(made);
      categories.add(made);
      return made;
    }

    Future<TransactionWallet> wallet(String name) async {
      if (name.isEmpty) return account;
      final found =
          accounts.where((a) => _plain(a.name) == _plain(name)).firstOrNull;
      if (found != null) return found;
      final made = account.copyWith(
        walletPk: uuid.v4(),
        name: name.trim(),
        dateCreated: now,
        dateTimeModified: Value(now),
        order: accounts.length,
      );
      await database.createOrUpdateWallet(made);
      accounts.add(made);
      return made;
    }

    final rows = <TransactionsCompanion>[];
    for (final e in entries) {
      final income = e.amount > 0;
      final main = await category(e.category, income);
      final sub = e.subcategory.isEmpty
          ? null
          : await category(e.subcategory, income, main);
      final key = uuid.v4();
      keys.add(key);
      rows.add(Transaction(
        transactionPk: key,
        name: e.title,
        amount: e.amount,
        note: '',
        categoryFk: main.categoryPk,
        subCategoryFk: sub?.categoryPk,
        walletFk: (await wallet(e.account)).walletPk,
        dateCreated: e.date,
        dateTimeModified: now,
        income: income,
        paid: true,
        skipPaid: false,
        methodAdded: MethodAdded.csv,
      ).toCompanion(true));
    }
    await database.createBatchTransactionsOnly(rows);
  });
  return keys;
}

/// A table to fill in, with the column names the import knows.
String csvExample(DateTime day) {
  String at(int back) => DateFormat('yyyy-MM-dd', 'en')
      .format(DateTime(day.year, day.month, day.day - back));
  return const ListToCsvConverter().convert([
    ['Date', 'Amount', 'Category', 'Title', 'Account'],
    [at(0), '-50', 'Groceries', 'Fruits and vegetables', ''],
    [at(1), '250', 'Salary', 'Bonus', ''],
  ]);
}
