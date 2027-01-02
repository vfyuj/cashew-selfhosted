Map<String, dynamic> getDefaultPreferences() => {
      // Of the person, kept on the server: see perUserViewSettings.dart.
      'username': '',
      'locale': 'System', // a language code or "System"
      'firstDayOfWeek': -1, // -1 by language, 0 Sunday, 1 Monday
      'alwaysShowDecimals': false,
      // Digits after the separator by currency. Missing = worked out by rate.
      'currencyDecimals': <String, dynamic>{},
      // The main account, whose currency all totals are in.
      'selectedWalletPk': '0',
      'walletOrder': <dynamic>[],
      // Where the main account stood before it became the main one.
      'mainWalletPlace': null,
      'hiddenWalletPks': <dynamic>[],
      'homeBlocks': <dynamic>['recent'],
      'homeBlocksWide': <dynamic>[
        'recent',
        'envelopes',
        'upcoming',
        'cashFlow',
        'netWorth'
      ],

      // Of the household, kept on the server.
      'automaticallyPayUpcoming': true,
      'automaticallyPayRepetitive': true,
      'automaticallyPaySubscriptions': true,
      'cachedCurrencyExchange': <String, dynamic>{},

      // Of this device.
      'serverUrl': '',
      'currentUserEmail': '',
      'hasSignedIn': false,
      'lastLoginVersion': '',
      'requireAuth': false,
      'notifications': true,
      'notificationHour': 20,
      'notificationMinute': 0,
      'notificationsUpcomingTransactions': true,
      'notificationScanning': false,
    };
