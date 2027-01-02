import 'dart:convert';

import 'package:cashew_selfhosted/struct/csvImport.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

CsvTable table(List<String> lines) =>
    CsvTable.read(utf8.encode(lines.join('\r\n')));

void main() {
  setUpAll(initializeDateFormatting);

  test('a table with names finds its columns by itself', () {
    final t = table([
      '\uFEFFDate,Amount,Category,Title,Account,Note',
      '2027-01-15 09:30:00,-12.5,Cafe,"Croissant, large",Cash,x',
      '2027-01-16,2300,Salary,,,',
      ',,,,,',
    ]);
    expect(t.kinds, [
      CsvKind.date,
      CsvKind.amount,
      CsvKind.category,
      CsvKind.title,
      CsvKind.account,
      CsvKind.none,
    ]);
    final entries = t.entries();
    expect(entries, hasLength(2));
    expect(entries[0]!.date, DateTime(2027, 1, 15, 9, 30));
    expect(entries[0]!.amount, -12.5);
    expect(entries[0]!.title, 'Croissant, large');
    expect(entries[0]!.account, 'Cash');
    expect(entries[1]!.amount, 2300);
    expect(t.isOrderUnclear, isFalse);
  });

  test('a table without names waits for its columns', () {
    final t = table(['15.01.2027;−12,50;Кафе;Круассан', '16.01.2027;−4;Кафе;']);
    expect(t.names, ['', '', '', '']);
    expect(t.isReady, isFalse);
    expect(t.entries(), isEmpty);
    t
      ..assign(0, CsvKind.date)
      ..assign(1, CsvKind.amount)
      ..assign(3, CsvKind.category)
      ..assign(2, CsvKind.category);
    expect(t.kinds[3], CsvKind.none);
    expect(t.entries().map((e) => e!.amount), [-12.5, -4]);
    expect(t.entries().first!.date, DateTime(2027, 1, 15));
  });

  test('a line that cannot be read is told apart, not guessed', () {
    final t = table([
      'date,amount,category',
      '2027-01-15,-5,Cafe',
      'soon,-5,Cafe',
      '2027-01-15,a lot,Cafe',
      '2027-01-15,-5,',
      'Total,-15,',
    ]);
    expect(t.entries().nonNulls, hasLength(1));
    expect(t.entries(), hasLength(5));
  });

  test('the sign may stand in a column of its own', () {
    final t = table([
      'Date,Description,Amount,Transaction Type,Category',
      '01/15/2027,Lunch,12.50,debit,Cafe',
      '01/16/2027,Bonus,250.00,credit,Salary',
    ]);
    expect(t.entries().map((e) => e!.amount), [-12.5, 250]);
    expect(t.entries().first!.title, 'Lunch');
  });

  test('sums as people write them', () {
    double? read(String text, [List<String> rest = const []]) =>
        csvAmount(text, csvDecimalMark([text, ...rest]));
    expect(read('−1 234,50 €'), -1234.5);
    expect(read('-1\u00a0234,5'), -1234.5);
    expect(read('1,234.50'), 1234.5);
    expect(read('1.234,50'), 1234.5);
    expect(read('1.234.567'), 1234567);
    expect(read('1,234,567'), 1234567);
    expect(read("1'234.50"), 1234.5);
    expect(read('(12.50)'), -12.5);
    expect(read('12'), 12);
    // Alone it could be either; its neighbours tell.
    expect(read('1,234'), 1.234 * 1000);
    expect(read('1,234', ['5,5']), 1.234);
    expect(read('1.234', ['1.234,00']), 1234);
    expect(read(''), isNull);
    expect(read('12 or 13.5 x 2'), isNull);
  });

  test('all dates of a table are read in one order', () {
    Map<String, DateTime> read(List<String> dates, [bool monthFirst = false]) =>
        csvDates(dates, monthFirst: monthFirst);
    expect(read(['03/04/2027'])['03/04/2027'], DateTime(2027, 4, 3));
    expect(read(['03/04/2027'], true)['03/04/2027'], DateTime(2027, 3, 4));
    // The second date leaves no doubt about the first.
    expect(
        read(['03/04/2027', '01/25/2027'])['03/04/2027'], DateTime(2027, 3, 4));
    expect(read(['15.01.27'])['15.01.27'], DateTime(2027, 1, 15));
    expect(read(['15.01.2027 08:05'])['15.01.2027 08:05'],
        DateTime(2027, 1, 15, 8, 5));
    expect(read(['2027-01-15T23:30:00.000Z']).values.single,
        DateTime(2027, 1, 15, 23, 30));
    expect(read(['31.02.2027', 'soon']), isEmpty);

    final unclear = table(['date,amount,category', '03/04/2027,1,a']);
    expect(unclear.isOrderUnclear, isTrue);
    unclear.monthFirst = true;
    expect(unclear.entries().single!.date, DateTime(2027, 3, 4));
  });

  test('something else is not a table', () {
    expect(() => table(['hello', 'there']), throwsFormatException);
    expect(() => table([]), throwsFormatException);
    expect(() => table(['date,amount,category']), throwsFormatException);
    expect(() => CsvTable.read([0xcf, 0xf0, 0xe8, 0x3b, 0xe2]),
        throwsFormatException);
  });

  test('the example loads', () {
    final t = CsvTable.read(utf8.encode(csvExample(DateTime(2027, 1, 18))));
    expect(t.entries().nonNulls, hasLength(2));
    expect(t.entries().first!.date, DateTime(2027, 1, 18));
  });
}
