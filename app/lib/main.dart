import 'dart:async';
import 'dart:io';

import 'package:cashew_selfhosted/struct/appLinks.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/homeWidgets.dart';
import 'package:cashew_selfhosted/struct/initializeBiometrics.dart';
import 'package:cashew_selfhosted/struct/keyboardIntents.dart';
import 'package:cashew_selfhosted/struct/languageMap.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/navigation.dart';
import 'package:cashew_selfhosted/struct/notificationScanning.dart';
import 'package:cashew_selfhosted/struct/notifications.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/struct/translationOverrides.dart';
import 'package:cashew_selfhosted/ui/entry/entry.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_displaymode/flutter_displaymode.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

bool get _android => !kIsWeb && Platform.isAndroid;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await EasyLocalization.ensureInitialized();
  sharedPreferences = await SharedPreferences.getInstance();
  await loadPersistedSelfHostedSession();
  await loadPersistedServerProfile();
  await initializeNotifications();
  await loadCurrencyJSON();
  await loadLanguageNamesJSON();
  // The localization delegate reads this map on the first frame.
  loadTranslationOverrides();
  await initializeSettings();
  tz.initializeTimeZones();
  try {
    tz.setLocalLocation(
        tz.getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
  } catch (_) {
    // The bundled database does not know this zone; reminders follow UTC.
  }
  if (_android) {
    _refreshRate();
    // Draw behind the system bars. Flutter only defaults to this when
    // targetSdk is 35+, and ours is 34. styles.xml makes the bars transparent.
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }
  runApp(InitializeLocalizations(child: InitializeApp(key: appStateKey)));
}

/// Some phones fall back to 60 Hz unless asked, and forget in the background.
Future<void> _refreshRate() async {
  if (!_android) return;
  try {
    await FlutterDisplayMode.setHighRefreshRate();
  } catch (error) {
    print('Could not set the refresh rate: $error');
  }
}

final appStateKey = GlobalKey<InitializeAppState>();

class InitializeApp extends StatefulWidget {
  const InitializeApp({super.key});

  @override
  State<InitializeApp> createState() => InitializeAppState();
}

class InitializeAppState extends State<InitializeApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => connectLedger());
  }

  void refreshAppState() => setState(() {});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ConnectionStateLedger>(
      valueListenable: ledgerState,
      builder: (context, state, _) {
        // A connection lost later is reported over the open screen, which may
        // hold a half-written form.
        final open = state == ConnectionStateLedger.ready || ledgerKeepsScreen;
        return MaterialApp(
          key: ValueKey(open ? 'app' : state),
          title: 'Cashew',
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          debugShowCheckedModeBanner: false,
          theme: uiTheme(),
          scrollBehavior: const _Scroll(),
          shortcuts: open ? shortcuts : null,
          actions: open ? keyboardIntents : null,
          home: open
              ? const Stack(children: [AppNavigator(), ConnectionNotice()])
              : state == ConnectionStateLedger.login
                  ? EntryPage(own: kIsWeb ? Uri.base.origin : null)
                  : EntryWaiting(state),
          // Above the navigator, so that the layers see the ledger too.
          builder: (context, child) =>
              open ? _Running(child: child!) : child!,
        );
      },
    );
  }
}

/// Everything that goes on while the app is open.
class _Running extends StatefulWidget {
  const _Running({required this.child});

  final Widget child;

  @override
  State<_Running> createState() => _RunningState();
}

class _RunningState extends State<_Running> {
  late final AppLifecycleListener _lifecycle;
  late final Timer _clock;
  int _day = DateTime.now().day;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _refreshRate();
        _checkDay();
        // Catches up at once. See specs/04-stage-2-instant-sync.md.
        resumeLiveSync();
      },
      // On Android the process commonly outlives the screen, and would go on
      // asking the server from someone's pocket.
      onPause: () {
        pauseLiveSync();
        refreshHomeWidgets();
      },
    );
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => _checkDay());
  }

  /// "Today" and the month in view follow the calendar.
  void _checkDay() {
    final today = DateTime.now().day;
    if (today == _day) return;
    _day = today;
    appStateKey.currentState?.refreshAppState();
  }

  @override
  void dispose() {
    _clock.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InitializeBiometrics(
        child: InitializeNotificationScanning(
          child: InitializeAppLinks(child: WatchLedger(child: widget.child)),
        ),
      );
}

/// A mouse drags like a finger does.
class _Scroll extends MaterialScrollBehavior {
  const _Scroll();

  @override
  Set<PointerDeviceKind> get dragDevices =>
      {PointerDeviceKind.touch, PointerDeviceKind.mouse};
}
