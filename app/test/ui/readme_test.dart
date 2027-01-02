import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/loans/loans.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/record/record_page.dart';
import 'package:cashew_selfhosted/ui/reports/reports.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/side_nav.dart';
import 'package:cashew_selfhosted/ui/transactions/transactions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_ledger.dart';
import 'support/demo_server.dart';
import 'support/shots.dart';

/// The pictures of the README, in English and with the invented household:
///   REDESIGN_SHOTS=<folder> flutter test test/ui/readme_test.dart
/// Then copy them from `<folder>/readme` to `docs/images`.
void main() {
  setUpAll(loadUiFonts);
  setUp(() {
    const blocks = ['recent', 'envelopes', 'upcoming', 'cashFlow', 'netWorth'];
    demoSettings({
      'username': 'Anna',
      'locale': 'en',
      'homeBlocks': blocks,
      'homeBlocksWide': blocks,
    });
    demoSession();
    shownMonth.value = null;
    transactionFilter.reset();
  });

  for (final (name, size, sections) in const [
    ('wide', wide, [UiSection.home]),
    (
      'phone',
      phone,
      [
        UiSection.home,
        UiSection.transactions,
        UiSection.envelopes,
      ]
    ),
  ]) {
    testWidgets('pictures of the README, $name', (tester) async {
      await showWithLedger(
          tester,
          Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, __, ___) => UiShell(startup: (_) {})),
          ),
          size: size,
          language: 'en');
      for (final section in sections) {
        uiShellKey.currentState!.show(section);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await shoot(tester, '$name-${section.name}',
            folder: 'readme', pixelRatio: 2, corner: size == wide ? 20 : 36);
      }
    });
  }

  for (final (name, page) in const [
    ('reports', ReportsPage()),
    ('account', AccountPage('0')),
    ('record', RecordPage()),
    ('loans', LoansPage()),
  ]) {
    testWidgets('pictures of the README, $name', (tester) async {
      await showWithLedger(tester, page, language: 'en');
      await shoot(tester, 'phone-$name',
          folder: 'readme', pixelRatio: 2, corner: 36);
    });
  }
}
