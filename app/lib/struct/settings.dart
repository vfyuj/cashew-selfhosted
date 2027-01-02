import 'dart:convert';

import 'package:cashew_selfhosted/main.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/perUserViewSettings.dart';
import 'package:package_info_plus/package_info_plus.dart';

Map<String, dynamic> appStateSettings = {};
PackageInfo? packageInfoGlobal;

/// What stays on the device. The rest belongs to the account or the household
/// and comes from the server.
String deviceSettingsJson() => jsonEncode({
      for (final entry in appStateSettings.entries)
        if (!syncedViewSettingKeys.contains(entry.key) &&
            !automationKeys.contains(entry.key) &&
            entry.key != 'cachedCurrencyExchange')
          entry.key: entry.value,
    });

Future<void> initializeSettings() async {
  packageInfoGlobal = await PackageInfo.fromPlatform();
  final settings = getDefaultPreferences();
  try {
    final stored = jsonDecode(sharedPreferences.getString('userSettings') ?? '{}')
        as Map<String, dynamic>;
    // Settings of older versions that no longer exist are left behind.
    for (final key in settings.keys) {
      if (stored[key] != null) settings[key] = stored[key];
    }
  } catch (error) {
    print('The stored settings could not be read: $error');
  }
  appStateSettings = settings;
  await sharedPreferences.setString('userSettings', deviceSettingsJson());
}

/// Saves a setting, on the server if it lives there. False if it refused.
Future<bool> updateSettings(String setting, Object? value,
    {required bool updateGlobalState}) async {
  if ((syncedViewSettingKeys.contains(setting) ||
          automationKeys.contains(setting)) &&
      !await saveOnlineSetting(setting, value)) {
    return false;
  }
  final changed = appStateSettings[setting] != value;
  appStateSettings[setting] = value;
  await sharedPreferences.setString('userSettings', deviceSettingsJson());
  if (updateGlobalState && changed) {
    appStateKey.currentState?.refreshAppState();
  }
  return true;
}
