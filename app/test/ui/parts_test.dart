import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/calculator.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/date_wheel.dart';
import 'package:cashew_selfhosted/ui/parts/month_strip.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/demo_household.dart';
import 'support/shots.dart';

void main() {
  setUpAll(loadUiFonts);

  CalculatorInput type(String keys, {int decimals = 2}) => keys.characters
      .fold(const CalculatorInput(''), (x, k) => x.press(k, decimals: decimals));

  group('calculator', () {
    test('multiplies and divides before adding', () {
      expect(type('12+3×4').value(), 24);
      expect(type('100−50÷4').value(), 87.5);
      expect(type('0,1+0,2').value(), .3);
    });

    test('ignores an unfinished end and survives dividing by zero', () {
      expect(type('12+').value(), 12);
      expect(type('12,').value(), 12);
      expect(type('12÷0').value(), 0);
      expect(type('').value(), 0);
    });

    test('keeps the input well formed', () {
      expect(type('007').text, '7');
      expect(type(',5').text, '0,5');
      expect(type('1,234').text, '1,23');
      expect(type('1,2,3').text, '1,23');
      expect(type('5+−3').text, '5−3');
      expect(type('+5').text, '5');
      expect(type('1,5', decimals: 0).text, '15');
      expect(type('0,12345678', decimals: 8).value(decimals: 8), .12345678);
    });

    test('typing replaces an opened amount, an operator continues it', () {
      final opened = CalculatorInput.of(-36.4);
      expect(opened.text, '36,4');
      expect(opened.press('5').text, '5');
      expect(opened.press('+').press('5').value(), 41.4);
      expect(CalculatorInput.of(1200).text, '1200');
      expect(CalculatorInput.of(0).text, '');
    });
  });

  test('a dark colour from version 2 becomes a readable pastel', () {
    for (final stored in ['0xff607d8b', '0xff4caf50', '0xffe91e63', '000080']) {
      final tone = UiTone.parse(stored);
      expect(tone.color.computeLuminance(), greaterThan(.35), reason: stored);
      expect(tone.ink, Colors.black);
    }
    expect(UiTone.parse('0xff2d2d2d').ink, Colors.white);
    expect(UiTone.parse(null).color, UiColors.lilac);
    expect(UiTone.parse('nonsense').color, UiColors.lilac);
  });

  testWidgets('a colour can be typed as a code', (tester) async {
    Color? picked;
    await showUi(
      tester,
      Builder(
        builder: (context) => UiAction('open', onTap: () async {
          picked = await pickCustomColor(context,
              initial: UiColors.lilac, name: 'Food', icon: const SizedBox());
        }),
      ),
    );
    Future<Color?> type(String text, String shown) async {
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('ECDCF5'), findsOneWidget);
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget);
      await tester.ensureVisible(find.byType(UiAction).last);
      await tester.tap(find.byType(UiAction).last);
      await tester.pumpAndSettle();
      return picked;
    }

    expect(await type('#a9d3ca', 'A9D3CA'), const Color(0xffa9d3ca));
    expect(await type('0xFFfddfb3', 'FDDFB3'), const Color(0xfffddfb3));
    // A dark code is kept exactly; only its look is softened.
    expect(await type('000080', '000080'), const Color(0xff000080));
    // An unfinished code changes nothing.
    expect(await type('12z', '12'), UiColors.lilac);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.text('ECDCF5'), findsNothing);
  });

  test('only the last emoji is taken from the keyboard', () {
    expect(lastEmoji('abc'), null);
    expect(lastEmoji('a🍕b👩‍🚀c'), '👩‍🚀');
    expect(lastEmoji('🇺🇦'), '🇺🇦');
  });

  test('the demo household adds up', () {
    final demo = DemoHousehold();
    for (final (i, balance) in DemoHousehold.balances.indexed) {
      final sum = demo.transactions
          .where((t) => t.paid && t.walletFk == '$i')
          .fold(0.0, (sum, t) => sum + t.amount);
      expect(sum, closeTo(balance, .001));
    }
    expect(demo.transactions.every((t) => t.income == t.amount > 0), isTrue);
  });

  testWidgets('month strip sizes follow the page under the finger',
      (tester) async {
    final first = monthIndex(DateTime(2026, 1));
    final pages = PageController(initialPage: 12);
    addTearDown(pages.dispose);
    await showUi(
      tester,
      Column(children: [
        MonthStrip(
            pages: pages,
            first: first,
            count: 36,
            initial: first + 12,
            onPickMonth: () {},
            onPickYear: () {}),
        Expanded(
          child: PageView.builder(
              controller: pages,
              itemCount: 36,
              itemBuilder: (_, i) => Center(child: Text('page $i'))),
        ),
      ]),
    );
    double width(String month) => tester.getRect(find.text(month)).width;
    final january = width('Январь'), february = width('Февраль');
    expect(january, greaterThan(february * 1.5));
    // Neighbours are centred 0.3 of the width away.
    expect(tester.getCenter(find.text('Февраль')).dx, closeTo(195 + 117, 1));
    await shoot(tester, 'parts month strip');

    final finger = await tester.startGesture(const Offset(300, 500));
    await finger.moveBy(const Offset(-30, 0));
    await finger.moveBy(const Offset(-165, 0));
    await tester.pump();
    expect(width('Январь'), lessThan(january));
    expect(width('Февраль'), greaterThan(february));
    await finger.up();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Март'));
    await tester.pumpAndSettle();
    expect(pages.page, 14);
  });

  testWidgets('segments answer to a tap and to a drag', (tester) async {
    var index = 0;
    await showUi(
      tester,
      Center(
        child: StatefulBuilder(
          builder: (_, set) => UiSegments(
              labels: const ['Расход', 'Доход', 'Перевод'],
              index: index,
              color: UiColors.peach,
              onChanged: (i) => set(() => index = i)),
        ),
      ),
    );
    await tester.tap(find.text('Доход'));
    await tester.pumpAndSettle();
    expect(index, 1);
    await tester.dragFrom(
        tester.getCenter(find.text('Доход')), const Offset(130, 0));
    await tester.pumpAndSettle();
    expect(index, 2);
  });

  testWidgets('the keypad takes a hardware keyboard', (tester) async {
    var input = const CalculatorInput('');
    var done = false;
    await showUi(
      tester,
      StatefulBuilder(
        builder: (_, set) => UiKeypad(
            input: input,
            color: UiColors.peach,
            onDone: () => done = true,
            onChanged: (x) => set(() => input = x)),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.digit4, character: '4');
    await tester.sendKeyEvent(LogicalKeyboardKey.period, character: '.');
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5, character: '5');
    expect(input.value(), 4.5);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(done, isTrue);
  });

  testWidgets('the date wheel keeps the time of day', (tester) async {
    DateTime? picked;
    await showUi(
      tester,
      Builder(
        builder: (context) => Center(
          child: UiAction('open', onTap: () async {
            picked = await pickUiDate(context,
                title: 'Дата',
                initial: DateTime(2027, 1, 12, 15, 20),
                now: demoNow);
          }),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    await shoot(tester, 'parts date');
    await tester.tap(find.text('Вчера'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(picked, DateTime(2027, 1, 17, 15, 20));
  });

  for (final (name, size, scale, locale) in [
    ('phone', phone, 1.0, const Locale('ru')),
    ('narrow, large font, German', narrow, 1.6, const Locale('de')),
  ]) {
    testWidgets('a layer with every part fits: $name', (tester) async {
      final demo = DemoHousehold(russian: locale.languageCode == 'ru');
      final wallet = demo.wallets.first;
      var chosen = UiColors.lilac;
      await showUi(
        tester,
        StatefulBuilder(
          builder: (context, set) => UiLayer(
            title: wallet.name,
            rare: [
              UiRound(Icons.more_horiz_rounded,
                  label: 'more', onTap: () {}, color: UiColors.onBase,
                  ink: Colors.white)
            ],
            dock: UiAction.dock('Сохранить', onTap: () {}),
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: RayCard(
                  tone: UiTone.parse(wallet.colour),
                  child: Text('1 863 €',
                      style: UiText.style(50, bold: true, tracking: -.04)),
                ),
              ),
              ColorDots(
                  value: chosen,
                  onChanged: (c) => set(() => chosen = c),
                  onCustom: () => pickCustomColor(context,
                      initial: chosen,
                      name: wallet.name,
                      icon: UiIconDisc(asset: wallet.iconName))),
              UiBox(title: 'Январь', trailing: '−18 €', children: [
                for (final c in demo.categories.skip(1).take(2))
                  UiRow(
                    title: c.name,
                    subtitle: 'Umsatzsteuervoranmeldung, $name',
                    leading: UiIconDisc(
                        asset: c.iconName,
                        color: UiTone.parse(c.colour).color),
                    trailing: Text('−18 €', style: UiText.bodyBold),
                    onTap: () {},
                  ),
                UiRow(title: 'Напоминание', toggled: true, onTap: () {}),
                const UiLine(.4, mark: .58),
                const SizedBox(height: 10),
              ]),
            ]),
          ),
        ),
        size: size,
        textScale: scale,
        locale: locale,
      );
      expect(tester.takeException(), isNull);
      await shoot(tester, 'parts layer ${size.width.round()}');
      await tester.tap(find.byType(UiRound).first);
      await tester.ensureVisible(find.byType(ColorDots));
      await tester.tap(find.descendant(
          of: find.byType(ColorDots), matching: find.byType(UiPress)).last);
      await tester.pumpAndSettle();
      expect(find.byType(Slider), findsOneWidget);
      await shoot(tester, 'parts colour ${size.width.round()}');
      expect(tester.takeException(), isNull);
    });
  }
}
