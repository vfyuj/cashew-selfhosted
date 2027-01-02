import 'settings.dart';

/// What follows a person between their devices. The server keeps each of them
/// with a version of its own: see docs/server/ledger.md.
const syncedViewSettingKeys = {
  'username',
  'locale',
  'firstDayOfWeek',
  'alwaysShowDecimals',
  'currencyDecimals',
  'selectedWalletPk',
  'walletOrder',
  'mainWalletPlace',
  'hiddenWalletPks',
  'homeBlocks',
  'homeBlocksWide',
};

/// What the server does by itself for the whole household.
const automationKeys = {
  'automaticallyPayUpcoming',
  'automaticallyPayRepetitive',
  'automaticallyPaySubscriptions'
};

Set<String> get hiddenWalletPks =>
    (appStateSettings['hiddenWalletPks'] as List? ?? [])
        .whereType<String>()
        .toSet();

bool isWalletHiddenForCurrentUser(String walletPk) =>
    hiddenWalletPks.contains(walletPk);

Future<void> setWalletHiddenForCurrentUser(String walletPk, bool hidden) async {
  final next = hiddenWalletPks;
  if (hidden) {
    next.add(walletPk);
  } else {
    next.remove(walletPk);
  }
  await updateSettings('hiddenWalletPks', next.toList(),
      updateGlobalState: false);
}
