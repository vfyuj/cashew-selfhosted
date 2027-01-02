import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/autoTransactionsPageNotifications.dart';
import 'package:cashew_selfhosted/pages/serverSetupWizardPage.dart';
import 'package:cashew_selfhosted/struct/currencyFunctions.dart';
import 'package:cashew_selfhosted/struct/iconObjects.dart';
import 'package:cashew_selfhosted/struct/keyboardIntents.dart';
import 'package:cashew_selfhosted/struct/logging.dart';
import 'package:cashew_selfhosted/widgets/fadeIn.dart';
import 'package:cashew_selfhosted/struct/languageMap.dart';
import 'package:cashew_selfhosted/struct/translationOverrides.dart';
import 'package:cashew_selfhosted/struct/initializeBiometrics.dart';
import 'package:cashew_selfhosted/widgets/util/appLinks.dart';
import 'package:cashew_selfhosted/widgets/util/onAppResume.dart';
import 'package:cashew_selfhosted/widgets/util/watchForDayChange.dart';
import 'package:cashew_selfhosted/widgets/watchAllWallets.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/struct/notificationsGlobal.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/widgets/navigationSidebar.dart';
import 'package:cashew_selfhosted/widgets/globalLoadingProgress.dart';
import 'package:cashew_selfhosted/struct/scrollBehaviorOverride.dart';
import 'package:cashew_selfhosted/widgets/globalSnackbar.dart';
import 'package:cashew_selfhosted/struct/initializeNotifications.dart';
import 'package:cashew_selfhosted/widgets/navigationFramework.dart';
import 'package:cashew_selfhosted/widgets/restartApp.dart';
import 'package:cashew_selfhosted/struct/customDelayedCurve.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cashew_selfhosted/colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:easy_localization/easy_localization.dart';

// Requires hot restart when changed
bool allowDebugFlags = true || kIsWeb;
bool allowDangerousDebugFlags = kDebugMode;

void main() async {
  captureLogs(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await EasyLocalization.ensureInitialized();
    sharedPreferences = await SharedPreferences.getInstance();
    await loadPersistedSelfHostedSession();
    await loadPersistedServerProfile();

    notificationPayload = await initializeNotifications();
    entireAppLoaded = false;
    await loadCurrencyJSON();
    await loadLanguageNamesJSON();
    // Before runApp: the localization delegate loads on the first frame and
    // reads this map. Synchronous, so it costs nothing here.
    loadTranslationOverrides();
    await initializeSettings();
    tz.initializeTimeZones();
    try {
      tz.setLocalLocation(tz
          .getLocation((await FlutterTimezone.getLocalTimezone()).identifier));
    } catch (_) {
      // flutter_timezone 5 returns a non-nullable TimezoneInfo, so there is no
      // null to fall back from any more -- but tz.getLocation still throws on an
      // identifier the bundled database doesn't carry. Same fallback, now
      // guarding the lookup rather than the lookup's argument.
      tz.setLocalLocation(tz.getLocation("America/New_York"));
    }
    iconObjects.sort((a, b) => (a.mostLikelyCategoryName ?? a.icon)
        .compareTo((b.mostLikelyCategoryName ?? b.icon)));
    setHighRefreshRate();
    // Draw behind the system bars. Flutter only defaults to this when targetSdk
    // is 35+, and ours is 34. The bars are made transparent in styles.xml.
    if (getPlatform(ignoreEmulation: true) == PlatformOS.isAndroid) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    runApp(
      InitializeLocalizations(
        child: RestartApp(
          child: InitializeApp(key: appStateKey),
        ),
      ),
    );
  });
}

GlobalKey<_InitializeAppState> appStateKey = GlobalKey();
GlobalKey<PageNavigationFrameworkState> pageNavigationFrameworkKey =
    GlobalKey();

class InitializeApp extends StatefulWidget {
  InitializeApp({Key? key}) : super(key: key);

  @override
  State<InitializeApp> createState() => _InitializeAppState();
}

class _InitializeAppState extends State<InitializeApp> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => connectLedger());
  }

  void refreshAppState() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ConnectionStateLedger>(
      valueListenable: ledgerState,
      builder: (context, state, _) {
        // A connection lost later is reported over the open screen, which may
        // hold a half-written form.
        if (state == ConnectionStateLedger.ready || ledgerKeepsScreen)
          return App();
        final message = switch (state) {
          ConnectionStateLedger.unknown => "ledger-unknown".tr(),
          ConnectionStateLedger.conflict => "ledger-conflict".tr(),
          ConnectionStateLedger.migration => "ledger-migration".tr(),
          ConnectionStateLedger.invalid => "error-saving".tr(),
          _ => "server-unreachable-description".tr(),
        };
        return MaterialApp(
          key: ValueKey(state),
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          theme: getLightTheme(),
          darkTheme: getDarkTheme(),
          home: state == ConnectionStateLedger.login
              ? const ServerSetupWizardPage()
              : Scaffold(
                  body: SafeArea(
                      child: Center(
                  child: state == ConnectionStateLedger.checking
                      ? const CircularProgressIndicator()
                      : Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(message, textAlign: TextAlign.center),
                              const SizedBox(height: 16),
                              FilledButton(
                                  onPressed: connectLedger,
                                  child: Text("try-again".tr())),
                              TextButton(
                                  onPressed: () async {
                                    await selfHostedLogout();
                                    disconnectLedger();
                                  },
                                  child: Text("logout".tr())),
                            ],
                          )),
                ))),
        );
      },
    );
  }
}

class App extends StatelessWidget {
  const App({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    print("Rebuilt Material App");
    return MaterialApp(
      showPerformanceOverlay: kProfileMode,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      shortcuts: shortcuts,
      actions: keyboardIntents,
      themeAnimationDuration: Duration(milliseconds: 400),
      themeAnimationCurve: CustomDelayedCurve(),
      key: ValueKey('CashewAppMain'),
      title: 'Cashew',
      theme: getLightTheme(),
      darkTheme: getDarkTheme(),
      scrollBehavior: ScrollBehaviorOverride(),
      themeMode: getSettingConstants(appStateSettings)["theme"],
      home: HandleWillPopScope(
        child: Stack(
          children: [
            Row(
              children: [
                NavigationSidebar(key: sidebarStateKey),
                Expanded(
                    child: Stack(
                  children: [
                    InitialPageRouteNavigator(),
                    GlobalSnackbar(key: snackbarKey),
                  ],
                )),
              ],
            ),
            GlobalLoadingIndeterminate(key: loadingIndeterminateKey),
            GlobalLoadingProgress(key: loadingProgressKey),
            ValueListenableBuilder(
              valueListenable: ledgerState,
              builder: (context, _, __) => !ledgerKeepsScreen
                  ? const SizedBox.shrink()
                  : SafeArea(
                      child: MaterialBanner(
                        content: Text("server-unreachable-description".tr()),
                        actions: [
                          TextButton(
                            onPressed: runLiveSyncCycle,
                            child: Text("try-again".tr()),
                          )
                        ],
                      ),
                    ),
            ),
            ValueListenableBuilder<bool?>(
              valueListenable: recoveredCommand,
              builder: (context, saved, _) => saved == null
                  ? const SizedBox.shrink()
                  : SafeArea(
                      child: MaterialBanner(
                        content: Text(
                            (saved ? 'ledger-confirmed' : 'ledger-unconfirmed')
                                .tr()),
                        actions: [
                          TextButton(
                            onPressed: () => recoveredCommand.value = null,
                            child: Text(MaterialLocalizations.of(context)
                                .okButtonLabel),
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
      builder: (context, child) {
        if (kReleaseMode) {
          ErrorWidget.builder = (FlutterErrorDetails errorDetails) {
            return Container(color: Colors.transparent);
          };
        }

        Widget mainWidget = OnAppResume(
          updateGlobalAppLifecycleState: true,
          onAppResume: () async {
            await setHighRefreshRate();
            // Restarts the poll and the wake-up socket, then catches up
            // immediately rather than waiting for the next tick.
            // See specs/04-stage-2-instant-sync.md.
            resumeLiveSync();
          },
          // Backgrounded: stop polling and drop the socket. On Android the
          // process commonly outlives the UI, so without this the phone kept
          // syncing on a timer in someone's pocket.
          onAppPaused: () => pauseLiveSync(),
          child: InitializeBiometrics(
            child: InitializeNotificationService(
              child: InitializeAppLinks(
                child: WatchForDayChange(
                  child: WatchSelectedWalletPk(
                    child: WatchAllWallets(
                      child: child ?? SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        if (kIsWeb) {
          return FadeIn(
              duration: Duration(milliseconds: 1000), child: mainWidget);
        } else {
          return mainWidget;
        }
      },
      // ),
    );
  }
}
