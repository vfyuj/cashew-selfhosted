import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// The name this person is greeted with.
String get personName {
  final own = (appStateSettings['username'] as String? ?? '').trim();
  return own.isNotEmpty ? own : cachedServerProfile?.displayName ?? '';
}

bool get isAdmin => cachedServerProfile?.isAdmin == true;

String roleName(bool admin) => (admin ? 'ui-administrator' : 'ui-member').tr();

/// The server without the protocol, as people say it.
String get serverHost {
  final url = selfHostedSession?.serverUrl ??
      (appStateSettings['serverUrl'] as String? ?? '');
  final uri = Uri.tryParse(url);
  return uri == null || uri.host.isEmpty
      ? url
      : uri.hasPort
          ? '${uri.host}:${uri.port}'
          : uri.host;
}

/// The dark card with the person's letter.
class PersonCard extends StatelessWidget {
  const PersonCard(this.detail, {super.key, this.onTap});

  final String detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final name = personName;
    final card = Container(
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
      decoration: BoxDecoration(
          color: UiColors.dark,
          borderRadius: BorderRadius.circular(UiShape.cardRadius)),
      child: Row(children: [
        UiIconDisc(
            letter: name.isEmpty ? '·' : name.characters.first.toUpperCase(),
            color: UiColors.peach,
            size: 60),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: UiText.style(21,
                      bold: true, height: 1.25, color: Colors.white)),
              Text(detail,
                  style: UiText.style(15,
                      height: 1.35, color: const Color(0xffcfcfcf))),
            ],
          ),
        ),
      ]),
    );
    return onTap == null
        ? card
        : UiPress(onTap: onTap, radius: UiShape.cardRadius, child: card);
  }
}

/// Everything that is not recorded daily.
class UiMore extends StatelessWidget {
  const UiMore({super.key});

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    double owed(bool lent) => ledger.loans
        .where((l) => !l.closed && l.lent == lent)
        .fold(0.0, (sum, l) => sum + l.leftInMain);
    final yours = owed(false), theirs = owed(true);
    final today = DateUtils.dateOnly(ledger.now);
    final overdue =
        ledger.due.where((t) => t.dateCreated.isBefore(today)).length;
    final categories = ledger.mainCategories(income: false).length +
        ledger.mainCategories(income: true).length;
    return ListView(
      padding: EdgeInsets.only(top: uiTopInset(context) + 6, bottom: 20),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          child: Semantics(
              header: true, child: Text('ui-more'.tr(), style: UiText.title)),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: UiShape.side),
          child: Column(children: [
            PersonCard(
                [roleName(isAdmin), if (serverHost.isNotEmpty) serverHost]
                    .join(', '),
                onTap: () => UiGo.me(context)),
            const SizedBox(height: 8),
            _Tiles([
              (
                'loan',
                'ui-loans',
                yours == 0 && theirs == 0
                    ? 'ui-loans-about'.tr()
                    : 'ui-loans-sum'
                        .tr(args: [ledger.money(yours), ledger.money(theirs)]),
                UiColors.peach,
                () => UiGo.loans(context)
              ),
              (
                'calendar',
                'ui-scheduled',
                overdue > 0
                    ? 'ui-overdue-n'.tr(args: ['$overdue'])
                    : 'ui-scheduled-about'.tr(),
                UiColors.lilac,
                () => UiGo.scheduled(context)
              ),
              (
                'charts',
                'ui-reports',
                'ui-reports-about'.tr(),
                UiColors.mint,
                () => UiGo.reports(context)
              ),
              (
                'wallet',
                'ui-accounts',
                uiCount('ui-accounts-n', ledger.accounts.length),
                UiColors.lilac,
                () => UiGo.accounts(context)
              ),
              (
                'bill',
                'ui-split-bill',
                'ui-split-about'.tr(),
                UiColors.mint,
                () => UiGo.split(context)
              ),
              (
                'box',
                'ui-categories',
                uiCount('ui-categories-n', categories),
                UiColors.peach,
                () => UiGo.categories(context)
              ),
            ]),
          ]),
        ),
        const SizedBox(height: 8),
        UiBox(children: [
          // Goals have no tile in the prototype; they get the first row.
          _row('target', UiColors.peach, 'ui-goals', 'ui-goals-about',
              () => UiGo.goals(context)),
          _row('settings', UiColors.lilac, 'settings', 'ui-settings-about',
              () => UiGo.settings(context)),
          if (isAdmin)
            _row('user', UiColors.peach, 'ui-people', 'ui-people-about',
                () => UiGo.people(context)),
          UiRow(
            leading:
                const UiIconDisc(asset: 'safe-box.png', color: UiColors.mint),
            title: 'ui-backups'.tr(),
            subtitle: _lastCopy(ledger),
            onTap: () => UiGo.backups(context),
          ),
        ]),
        UiBox(children: [
          _row('clock', UiColors.mint, 'ui-log', 'ui-log-about',
              () => UiGo.log(context)),
          _row('exchange-arrows', UiColors.peach, 'ui-currencies',
              'ui-currencies-about', () => UiGo.currencies(context)),
          UiRow(
            leading: const UiIconDisc(asset: 'note.png', color: UiColors.mint),
            title: 'ui-about'.tr(),
            trailing: Text(packageInfoGlobal?.version ?? '',
                style: UiText.style(15, color: UiColors.muted)),
            onTap: () => UiGo.about(context),
          ),
        ]),
      ],
    );
  }

  Widget _row(String icon, Color color, String name, String detail,
          VoidCallback onTap) =>
      UiRow(
        leading: UiIconDisc(asset: '$icon.png', color: color),
        title: name.tr(),
        subtitle: detail.tr(),
        onTap: onTap,
      );

  /// This device remembers only the copies it made itself.
  String _lastCopy(Ledger ledger) {
    if (selfHostedSession == null || cachedServerProfile == null) {
      return 'ui-backups-about'.tr();
    }
    final last = sharedPreferences.getInt(LedgerBackups().lastKey);
    return last == null
        ? 'ui-backups-about'.tr()
        : 'ui-last-copy'.tr(args: [
            ledger.dayInside(DateTime.fromMillisecondsSinceEpoch(last))
          ]);
  }
}

class _Tiles extends StatelessWidget {
  const _Tiles(this.tiles);

  final List<(String, String, String, Color, VoidCallback)> tiles;

  @override
  Widget build(BuildContext context) => UiGrid(columns: 2, gap: 8, children: [
        for (final (icon, name, detail, color, go) in tiles)
          UiPress(
            onTap: go,
            radius: 26,
            child: Container(
              constraints: const BoxConstraints(minHeight: 118),
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              decoration: BoxDecoration(
                  color: color, borderRadius: BorderRadius.circular(26)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  UiPicture(asset: '$icon.png', size: 40),
                  const SizedBox(height: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // One long word must not break in the middle.
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(name.tr(), style: UiText.row)),
                      Text(detail,
                          style: UiText.style(14,
                              height: 1.3, color: const Color(0xff4a4a4a))),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ]);
}
