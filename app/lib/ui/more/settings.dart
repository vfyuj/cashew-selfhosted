import 'dart:math';

import 'package:cashew_selfhosted/struct/initializeBiometrics.dart';
import 'package:cashew_selfhosted/struct/initializeNotifications.dart';
import 'package:cashew_selfhosted/struct/languageMap.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show firstWeekday;
import 'package:cashew_selfhosted/ui/home/home_settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/more/more.dart' show isAdmin;
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/notificationsSettings.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// A value at the right edge of a row.
class RowValue extends StatelessWidget {
  const RowValue(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(
            maxWidth: min(390, MediaQuery.sizeOf(context).width) * .42),
        child: Text(text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: UiText.style(15, height: 1.3, color: UiColors.muted)),
      );
}

class UiSettings extends StatefulWidget {
  const UiSettings({super.key, this.native = !_web, this.lockable});

  static const _web = bool.fromEnvironment('dart.library.js_interop');

  /// Reminders work only in an installed application, not in a browser.
  final bool native;

  /// Null asks the device whether it knows a face or a finger.
  final bool? lockable;

  @override
  State<UiSettings> createState() => _UiSettingsState();
}

class _UiSettingsState extends State<UiSettings> {
  Future<bool> _set(String key, dynamic value, {bool redraw = true}) async {
    final saved = await uiSetting(
        context, () => updateSettings(key, value, updateGlobalState: redraw));
    if (mounted) setState(() {});
    return saved;
  }

  bool _on(String key) => appStateSettings[key] == true;

  Widget _switch(String title, String key,
          {String? detail,
          bool inverted = false,
          Future<void> Function()? then}) =>
      UiRow(
        title: title.tr(),
        subtitle: detail,
        toggled: _on(key) != inverted,
        onTap: () async {
          if (await _set(key, !_on(key))) await then?.call();
        },
      );

  Future<void> _language() async {
    final chosen = await askChoice<String>(
        context,
        'language'.tr(),
        [
          ('System', 'ui-as-device'.tr()),
          for (final key in supportedLocales.keys)
            (key, languageDisplayFilter(key)),
        ],
        '${appStateSettings['locale']}');
    if (chosen == null || !mounted) return;
    if (!await _set('locale', chosen, redraw: false) || !mounted) return;
    final locale = supportedLocales[chosen];
    locale == null
        ? await context.resetLocale()
        : await context.setLocale(locale);
  }

  String _weekday(int index) => DateFormat.EEEE(Ledger.read(context).locale)
      .format(DateTime.utc(2023, 12, 31 + index))
      .capitalize;

  Future<void> _week() async {
    final chosen = await askChoice<int>(
        context,
        'ui-week-start'.tr(),
        [
          for (final day in const [1, 0]) (day, _weekday(day))
        ],
        firstWeekday(context));
    if (chosen != null && mounted) await _set('firstDayOfWeek', chosen);
  }

  TimeOfDay get _hour => TimeOfDay(
      hour: appStateSettings['notificationHour'] as int? ?? 20,
      minute: appStateSettings['notificationMinute'] as int? ?? 0);

  Future<void> _reminder() async {
    if (!_on('notifications')) {
      await cancelDailyNotification();
    } else if (await initializeNotificationsPlatform() && mounted) {
      await setDailyNotifications(context);
    }
  }

  Future<void> _pickHour() async {
    final chosen = await showTimePicker(context: context, initialTime: _hour);
    if (chosen == null || !mounted) return;
    await _set('notificationHour', chosen.hour, redraw: false);
    await _set('notificationMinute', chosen.minute, redraw: false);
    await _reminder();
  }

  Future<void> _warnings() async {
    if (!_on('notificationsUpcomingTransactions')) {
      await cancelUpcomingTransactionsNotification();
    } else if (await initializeNotificationsPlatform() && mounted) {
      await setUpcomingNotifications(context);
    }
  }

  /// Turning the lock on or off takes the same proof as opening it.
  Future<void> _lock() async {
    final proof = await checkBiometrics(checkAlways: true);
    if (!mounted) return;
    if (proof == AuthResult.authenticated) {
      await _set('requireAuth', !_on('requireAuth'), redraw: false);
    } else if (proof == AuthResult.error) {
      uiToast(context, 'ui-lock-unavailable'.tr());
    }
  }

  @override
  Widget build(BuildContext context) => UiLayer(
        title: 'settings'.tr(),
        child: UiMasonry(children: [
          UiBox(title: 'ui-look'.tr(), children: [
            UiRow(
              title: 'ui-home-page'.tr(),
              subtitle: 'ui-home-page-about'.tr(),
              onTap: () => UiGo.layer(context,
                  HomeSettings(wide: UiPlace.of(context) == UiPlace.page)),
            ),
          ]),
          UiBox(title: 'ui-language-and-formats'.tr(), children: [
            UiRow(
              title: 'language'.tr(),
              trailing: RowValue(appStateSettings['locale'] == 'System'
                  ? 'ui-as-device'.tr()
                  : languageDisplayFilter('${appStateSettings['locale']}')),
              onTap: _language,
            ),
            UiRow(
              title: 'ui-week-start'.tr(),
              trailing: RowValue(_weekday(firstWeekday(context))),
              onTap: _week,
            ),
            _switch('ui-cents', 'alwaysShowDecimals',
                inverted: true, detail: 'ui-cents-about'.tr()),
          ]),
          if (widget.native)
            UiBox(title: 'ui-notifications'.tr(), children: [
              _switch('ui-remind', 'notifications',
                  detail: _on('notifications') ? null : 'ui-every-daily'.tr(),
                  then: _reminder),
              if (_on('notifications'))
                UiRow(
                  title: 'ui-remind-when'.tr(),
                  trailing: RowValue(_hour.format(context)),
                  onTap: _pickHour,
                ),
              _switch('ui-warn', 'notificationsUpcomingTransactions',
                  detail: 'ui-warn-about'.tr(), then: _warnings),
            ]),
          UiBox(title: 'ui-auto-pay'.tr(), children: [
            _switch('ui-auto-upcoming', 'automaticallyPayUpcoming'),
            _switch('ui-auto-repeating', 'automaticallyPayRepetitive'),
            _switch('ui-subscriptions', 'automaticallyPaySubscriptions'),
            if (cachedServerProfile?.sharesHousehold == true)
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 8),
                child: Text('ui-auto-for-all'.tr(), style: UiText.small),
              ),
          ]),
          if (widget.native && (widget.lockable ?? authAvailable))
            UiBox(title: 'ui-protection'.tr(), children: [
              UiRow(
                title: 'ui-lock'.tr(),
                toggled: _on('requireAuth'),
                onTap: _lock,
              ),
            ]),
          // On a phone these stand under "more".
          if (UiPlace.of(context) == UiPlace.page)
            UiBox(title: 'ui-management'.tr(), children: [
              for (final (icon, color, name, go) in [
                if (isAdmin) ('user', UiColors.peach, 'ui-people', UiGo.people),
                ('safe-box', UiColors.mint, 'ui-backups', UiGo.backups),
                ('clock', UiColors.mint, 'ui-log', UiGo.log),
                (
                  'exchange-arrows',
                  UiColors.peach,
                  'ui-currencies',
                  UiGo.currencies
                ),
                ('note', UiColors.mint, 'ui-about', UiGo.about),
              ])
                UiRow(
                  leading: UiIconDisc(asset: '$icon.png', color: color),
                  title: name.tr(),
                  onTap: () => go(context),
                ),
            ]),
        ]),
      );
}

extension on String {
  String get capitalize =>
      isEmpty ? this : this[0].toUpperCase() + substring(1);
}
