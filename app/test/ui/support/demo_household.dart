import 'package:cashew_selfhosted/database/tables.dart';
import 'package:drift/drift.dart' show Value;

/// The invented household of the redesign: Anna, five accounts, a Monday,
/// 18 January 2027. The same data fills the prototype, so a Flutter screenshot
/// can be laid next to the prototype's. Nothing here comes from a real person.
final demoNow = DateTime(2027, 1, 18, 9, 41);

/// Names come in English and, for comparing with the prototype, in Russian.
class DemoHousehold {
  DemoHousehold({this.russian = false});

  final bool russian;
  String _t(String en, String ru) => russian ? ru : en;

  String get person => _t('Anna', 'Анна');

  static const lilac = '0xffecdcf5', mint = '0xffcde5e0', peach = '0xfffddfb3';

  late final List<TransactionWallet> wallets = [
    for (final (i, (name, icon, colour, currency)) in [
      (_t('Joint card', 'Общая карта'), 'wallet', '0xff2d2d2d', 'eur'),
      (_t('Cash', 'Наличные'), 'money', '0xffdcc4ea', 'eur'),
      (_t('Savings', 'Накопления'), 'piggy-bank', mint, 'eur'),
      (_t('Dollars', 'Долларовый'), 'dollar-coin', peach, 'usd'),
      (_t('Holiday', 'На отпуск'), 'plane', lilac, 'eur'),
    ].indexed)
      TransactionWallet(
        walletPk: '$i',
        name: name,
        iconName: '$icon.png',
        colour: colour,
        dateCreated: DateTime(2026),
        order: i,
        currency: currency,
        decimals: 2,
      )
  ];

  static const balances = [1863.0, 93.0, 5400.0, 1250.0, 780.0];

  /// English name, Russian name, icon, colour, January plan, spent, children.
  static const _expense = [
    ('Groceries', 'Продукты', 'groceries', mint, 600.0, 319.0, [
      ('Supermarket', 'Супермаркет', 'shopping-cart'),
      ('Market', 'Рынок', 'fruit'),
      ('Bakery', 'Пекарня', 'bread'),
      ('Drinks', 'Напитки', 'bottles'),
    ]),
    ('Eating out', 'Кафе', 'cutlery', peach, 220.0, 236.0, [
      ('Lunches', 'Обеды', 'food-tray'),
      ('Coffee', 'Кофе', 'coffee-cup'),
      ('Delivery', 'Доставка', 'pizza'),
    ]),
    ('Housing', 'Жильё', 'house', lilac, 950.0, 820.0, [
      ('Rent', 'Аренда', 'key'),
      ('Repairs', 'Ремонт', 'color-palette'),
      ('Furniture', 'Мебель', 'furniture'),
    ]),
    ('Leisure', 'Досуг', 'popcorn', peach, 180.0, 74.0, [
      ('Cinema', 'Кино', 'tickets'),
      ('Games', 'Игры', 'gamepad'),
    ]),
    ('Transport', 'Транспорт', 'tram', mint, 140.0, 61.0, [
      ('Bus', 'Автобус', 'school-bus'),
      ('Car', 'Машина', 'car'),
      ('Fuel', 'Топливо', 'fuel'),
    ]),
    ('Shopping', 'Покупки', 'shopping', lilac, 310.0, 380.0, <_Sub>[]),
    ('Health', 'Здоровье', 'sports', peach, 120.0, 38.0, <_Sub>[]),
    ('Gifts', 'Подарки', 'gift', lilac, 80.0, 40.0, <_Sub>[]),
    ('Education', 'Учёба', 'graduation', mint, 0.0, 0.0, <_Sub>[]),
    ('Beauty', 'Красота', 'flower', lilac, 0.0, 45.0, <_Sub>[]),
    ('Bills', 'Счета', 'bills', mint, 90.0, 64.0, <_Sub>[]),
    ('Travel', 'Поездки', 'plane', peach, 300.0, 430.0, <_Sub>[]),
    ('Memberships', 'Абонементы', 'subscription', lilac, 30.0, 0.0, <_Sub>[]),
  ];
  static const _income = [
    ('Salary', 'Зарплата', 'briefcase', mint, 4200.0, 2300.0),
    ('Gifts', 'Подарки', 'gift', lilac, 0.0, 0.0),
    ('Interest', 'Проценты', 'increase', peach, 20.0, 26.0),
  ];

  static String expensePk(int i) => 'e$i';
  static String incomePk(int i) => 'i$i';

  late final List<TransactionCategory> categories = [
    _category('0', _t('Balance correction', 'Исправление баланса'), 'charts',
        lilac, 99),
    for (final (i, c) in _expense.indexed) ...[
      _category(expensePk(i), _t(c.$1, c.$2), c.$3, c.$4, i),
      for (final (j, s) in c.$7.indexed)
        _category('e${i}s$j', _t(s.$1, s.$2), s.$3, c.$4, j,
            parent: expensePk(i)),
    ],
    for (final (i, c) in _income.indexed)
      _category(
          incomePk(i), _t(c.$1, c.$2), c.$3, c.$4, _expense.length + i,
          income: true),
  ];

  TransactionCategory _category(
          String pk, String name, String icon, String colour, int order,
          {String? parent, bool income = false}) =>
      TransactionCategory(
        categoryPk: pk,
        name: name,
        iconName: '$icon.png',
        colour: colour,
        dateCreated: DateTime(2026),
        order: order,
        income: income,
        mainCategoryPk: parent,
      );

  late final List<CategoryEnvelope> envelopes = [
    for (final (i, c) in _expense.indexed)
      if (c.$5 > 0) _envelope(expensePk(i), c.$5),
    for (final (i, c) in _income.indexed)
      if (c.$5 > 0) _envelope(incomePk(i), c.$5),
  ];

  CategoryEnvelope _envelope(String category, double amount) =>
      CategoryEnvelope(
        envelopePk: '$category:2026-01',
        categoryFk: category,
        periodStart: DateTime(2026),
        amount: amount,
        walletFk: '0',
      );

  final archived = [
    ArchivedCategory(categoryPk: 'e12', archivedFrom: DateTime(2027)),
  ];

  /// Three open loans, a repaid one, and a savings goal.
  late final List<Objective> objectives = [
    _objective('l0', _t('Bicycle', 'Велосипед'), 'bicycle', 300,
        lent: true, colour: peach),
    _objective('l1', _t('Concert tickets', 'Билеты на концерт'), 'tickets', 50,
        lent: true, colour: peach, wallet: '3'),
    _objective('l2', _t('Renovation', 'Ремонт'), 'color-palette', 1200),
    _objective('l3', _t('Laptop', 'Ноутбук'), 'laptop', 640),
    Objective(
      objectivePk: 'g0',
      type: ObjectiveType.goal,
      name: _t('New camera', 'Новая камера'),
      amount: 900,
      order: 4,
      colour: mint,
      iconName: 'camera.png',
      dateCreated: DateTime(2026, 10),
      endDate: DateTime(2027, 6),
      income: true,
      pinned: true,
      archived: false,
      walletFk: '0',
    ),
  ];

  Objective _objective(String pk, String name, String icon, double amount,
          {bool lent = false, String colour = lilac, String wallet = '0'}) =>
      Objective(
        objectivePk: pk,
        type: ObjectiveType.loan,
        name: name,
        amount: amount,
        order: int.parse(pk.substring(1)),
        colour: colour,
        iconName: '$icon.png',
        dateCreated: DateTime(2026, 9),
        income: lent,
        pinned: true,
        archived: false,
        walletFk: wallet,
      );

  late final List<Transaction> transactions = _transactions();

  List<Transaction> _transactions() {
    final result = <Transaction>[];
    void add(String en, String ru, String category, DateTime day, double amount,
        {int wallet = 0,
        String? sub,
        String? loan,
        String? goal,
        TransactionSpecialType? type,
        BudgetReoccurence? every,
        bool paid = true,
        bool skipped = false,
        DateTime? end,
        String? pair}) {
      final n = result.length;
      result.add(Transaction(
        transactionPk: 't$n',
        pairedTransactionFk: pair,
        name: _t(en, ru),
        amount: amount,
        note: '',
        categoryFk: category,
        subCategoryFk: sub,
        walletFk: '$wallet',
        // Later rows are older within a day, as in the prototype's list.
        dateCreated: day.add(Duration(hours: 9, minutes: 40 - n % 40)),
        originalDateDue: day,
        income: amount > 0,
        periodLength: every == null ? null : 1,
        reoccurrence: every,
        endDate: end,
        type: type,
        paid: paid,
        skipPaid: skipped,
        createdAnotherFutureTransaction: false,
        objectiveLoanFk: loan,
        objectiveFk: goal,
      ));
    }

    DateTime jan(int day) => DateTime(2027, 1, day);
    DateTime dec(int day) => DateTime(2026, 12, day);

    add('Lunch', 'Обед', 'e1', jan(18), -18, sub: 'e1s0');
    add('Bakery', 'Пекарня', 'e0', jan(18), -9, wallet: 1, sub: 'e0s2');
    add('Market', 'Рынок', 'e0', jan(17), -36.4, wallet: 1, sub: 'e0s1');
    add('Board game', 'Настольная игра', 'e3', jan(16), -48, sub: 'e3s1');
    add('Pizza', 'Пицца', 'e1', jan(16), -54.5, sub: 'e1s2');
    add('Taxi', 'Такси', 'e4', jan(15), -12);
    add('Supermarket', 'Супермаркет', 'e0', jan(14), -79.4, sub: 'e0s0');
    add('Pharmacy', 'Аптека', 'e6', jan(13), -38, wallet: 1);
    add('Dinner with friends', 'Ужин с друзьями', 'e1', jan(12), -118);
    add('Trainers', 'Кроссовки', 'e5', jan(11), -145);
    add('Salary', 'Зарплата', 'i0', jan(10), 2300);
    add('Supermarket', 'Супермаркет', 'e0', jan(9), -96.2, sub: 'e0s0');
    add('Bicycle', 'Велосипед', 'i1', jan(8), 70, loan: 'l0');
    add('Coffee', 'Кофе', 'e1', jan(8), -28, sub: 'e1s1');
    add('Cinema', 'Кино', 'e3', jan(7), -26, sub: 'e3s0');
    add('Lunch', 'Обед', 'e1', jan(6), -17.5, sub: 'e1s0');
    add('Bouquet', 'Букет', 'e7', jan(5), -40, wallet: 1);
    add('Renovation', 'Ремонт', 'e2', jan(5), -150, loan: 'l2');
    add('Interest', 'Проценты', 'i2', jan(5), 12, wallet: 2);
    add('Supermarket', 'Супермаркет', 'e0', jan(4), -98, sub: 'e0s0');
    add('Internet', 'Интернет', 'e10', jan(4), -64);
    add('Travel pass', 'Проездной', 'e4', jan(3), -49, sub: 'e4s0');
    add('Rent', 'Аренда', 'e2', jan(2), -820, sub: 'e2s0');
    add('New camera', 'Новая камера', 'i1', jan(3), 180, wallet: 2, goal: 'g0');

    // December and earlier.
    add('Holiday gifts', 'Подарки к празднику', 'e7', dec(30), -96);
    add('Supermarket', 'Супермаркет', 'e0', dec(29), -88.3, sub: 'e0s0');
    add('Dinner', 'Ужин', 'e1', dec(27), -64);
    add('Bicycle', 'Велосипед', 'i1', dec(12), 50, loan: 'l0');
    add('Salary', 'Зарплата', 'i0', dec(10), 2300);
    add('Renovation', 'Ремонт', 'e2', dec(5), -150, loan: 'l2');
    add('Rent', 'Аренда', 'e2', dec(2), -820, sub: 'e2s0');
    add('Renovation', 'Ремонт', 'e2', DateTime(2026, 11, 5), -150, loan: 'l2');
    add('Laptop', 'Ноутбук', 'e5', DateTime(2026, 10, 1), -640, loan: 'l3');

    // Scheduled payments.
    const monthly = BudgetReoccurence.monthly,
        yearly = BudgetReoccurence.yearly,
        repeating = TransactionSpecialType.repetitive,
        subscription = TransactionSpecialType.subscription;
    add('Insurance', 'Страховка', 'e10', jan(15), -240,
        type: repeating, every: yearly, paid: false);
    add('Internet', 'Интернет', 'e10', jan(20), -35,
        type: repeating, every: monthly, paid: false);
    add('Internet', 'Интернет', 'e10', dec(20), -35,
        type: repeating, every: monthly, paid: false, skipped: true);
    add('Music', 'Музыка', 'e3', jan(22), -11,
        type: subscription,
        every: monthly,
        paid: false,
        end: DateTime(2027, 6, 22));
    add('Advance', 'Аванс', 'i0', jan(25), 1900,
        type: repeating, every: monthly, paid: false);
    add('Films online', 'Кино онлайн', 'e3', jan(28), -13,
        wallet: 3, type: subscription, every: monthly, paid: false);
    add('Rent', 'Аренда', 'e2', DateTime(2027, 2, 2), -820,
        sub: 'e2s0', type: repeating, every: monthly, paid: false);
    add('Photo cloud', 'Облако для фото', 'e10', DateTime(2027, 6, 4), -30,
        type: subscription, every: yearly, paid: false);

    // Opening balances, so every account shows the prototype's total.
    for (final (i, balance) in balances.indexed) {
      final moved = result
          .where((t) => t.walletFk == '$i' && t.paid)
          .fold(0.0, (sum, t) => sum + t.amount);
      add('', '', '0', DateTime(2026, 9, 1),
          double.parse((balance - moved).toStringAsFixed(2)),
          wallet: i);
    }
    return result;
  }

  Future<void> writeTo(FinanceDatabase database) => database.batch((b) {
        b.insertAll(database.wallets, wallets);
        b.insertAll(
            database.categories, [
          for (final c in categories)
            if (c.mainCategoryPk == null) c,
          for (final c in categories)
            if (c.mainCategoryPk != null) c,
        ]);
        b.insertAll(database.categoryEnvelopes, envelopes);
        b.insertAll(database.archivedCategories, archived);
        b.insertAll(database.objectives, objectives);
        b.insertAll(database.transactions, [
          for (final t in transactions)
            t.toCompanion(false).copyWith(
                dateTimeModified: Value(DateTime(2027, 1, 18))),
        ]);
      });
}

typedef _Sub = (String, String, String);
