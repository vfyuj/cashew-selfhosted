import 'package:cashew_selfhosted/ui/accounts/account_form.dart';
import 'package:cashew_selfhosted/ui/accounts/account_page.dart';
import 'package:cashew_selfhosted/ui/categories/category_form.dart';
import 'package:cashew_selfhosted/ui/home/deck.dart';
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_ledger.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);
  setUp(demoSettings);

  double contrast(Color a, Color b) {
    final x = a.computeLuminance() + .05, y = b.computeLuminance() + .05;
    return x > y ? x / y : y / x;
  }

  test('a bank colour is kept as it is and stays readable', () {
    for (final color in UiColors.accountSwatches) {
      final tone = UiTone.parse(uiHex(color));
      expect(tone.color, color);
      expect(contrast(tone.color, tone.ink), greaterThan(4.5),
          reason: uiHex(color));
      // The rays are all that is left of the colour on the main account.
      expect(contrast(tone.ray, UiColors.dark), greaterThan(1.9),
          reason: uiHex(color));
    }
    expect(UiColors.accountSwatches, contains(UiColors.account));
    expect(UiColors.swatches, hasLength(14));
    expect(UiColors.swatches, contains(UiColors.category));
    expect(UiColors.swatches, contains(UiColors.goal));
  });

  testWidgets('only the main account is black, with its own rays',
      (tester) async {
    final ledger = demoLedger();
    final main = ledger.walletsByPk[ledger.mainWalletPk]!
        .copyWith(colour: const Value('0xfffee600'));
    final other = main.copyWith(walletPk: '1');
    expect(ledger.accountTone(main).color, UiColors.dark);
    expect(ledger.accountTone(main).ray, UiTone.parse('0xfffee600').ray);
    expect(ledger.accountTone(other), UiTone.parse('0xfffee600'));
    for (final color in UiColors.accountSwatches) {
      final light = UiTone.of(color).asMain.lightRay;
      expect(light.computeLuminance(), greaterThan(.7), reason: uiHex(color));
      // As in the small cards of the record form.
      final behind =
          Color.alphaBlend(light.withValues(alpha: .35), UiColors.dark);
      expect(contrast(behind, Colors.white), greaterThan(4.4),
          reason: uiHex(color));
    }
  });

  testWidgets('the cards of every bank colour', (tester) async {
    final ledger = demoLedger();
    final wallet = ledger.walletsByPk['1']!;
    for (final main in [false, true]) {
      await showWithLedger(
        tester,
        ColoredBox(
          color: Colors.black,
          child: GridView.count(
            crossAxisCount: 2,
            childAspectRatio: UiShape.cardRatio,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              for (final color in UiColors.accountSwatches)
                AccountCard(
                    wallet.copyWith(
                        walletPk: main ? ledger.mainWalletPk : '1',
                        colour: Value(uiHex(color))),
                    '1 250 €'),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await shoot(tester, main ? 'Цвета основного' : 'Цвета счетов');
    }
  });

  testWidgets('a card looks the same on every page of the account',
      (tester) async {
    RayPainter card() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((paint) => paint.painter)
        .whereType<RayPainter>()
        .first;
    final account = demoLedger().walletsByPk['1']!;
    final looks = <(UiTone, double)>[];
    for (final page in [
      Center(
          child: SizedBox(
              width: 374, height: 236, child: AccountCard(account, '93 €'))),
      const AccountPage('1'),
      AccountForm(account: account),
    ]) {
      await showWithLedger(tester, page);
      looks.add((card().tone, card().strength));
      await shoot(tester, 'Карточка ${looks.length}');
    }
    expect(looks.toSet(), hasLength(1));

    // White letters of the main account lie on its lightest ray.
    final main = demoLedger().accounts.first;
    await showWithLedger(
        tester,
        AccountForm(
            key: UniqueKey(),
            account: main.copyWith(colour: const Value('0xfffee600'))));
    await shoot(tester, 'Форма основного');
    final behind = Color.alphaBlend(
        const Color(0x8c000000), UiTone.parse('0xfffee600').asMain.lightRay);
    expect(contrast(behind, Colors.white), greaterThan(4.5));
  });

  testWidgets('the colours scroll to the custom one at the end',
      (tester) async {
    await showWithLedger(tester, const AccountForm());
    final dots = find.descendant(
        of: find.byType(ColorDots), matching: find.byType(UiPress));
    expect(dots, findsNWidgets(15));
    bool inView(Finder f) {
      final box = tester.getRect(f);
      return box.left >= 0 && box.right <= phone.width;
    }

    expect(inView(dots.at(10)), isTrue, reason: 'the chosen one');
    await tester.drag(find.byType(ColorDots), const Offset(-900, 0));
    await tester.pumpAndSettle();
    expect(inView(dots.last), isTrue);
    await tester.tap(dots.at(13));
    await tester.pumpAndSettle();
    await shoot(tester, 'Цвет счёта');

    final ledger = demoLedger();
    await showWithLedger(
        tester, AccountForm(key: UniqueKey(), account: ledger.accounts[3]));
    expect(inView(dots.last), isTrue, reason: 'its colour is a custom one');
    await shoot(tester, 'Свой цвет счёта');
  });

  testWidgets('a category offers the colours of the original', (tester) async {
    await showWithLedger(tester, const CategoryForm(income: false));
    expect(tester.widget<ColorDots>(find.byType(ColorDots)).colors,
        UiColors.swatches);
    await shoot(tester, 'Цвет категории');
  });
}
