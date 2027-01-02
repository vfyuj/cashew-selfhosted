import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/ui/entry/entry.dart' show callFailure;
import 'package:cashew_selfhosted/ui/more/more.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Explains a page under its boxes.
class UiExplain extends StatelessWidget {
  const UiExplain(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(28, 6, 28, 14),
        child: Text(text,
            textAlign: TextAlign.center,
            style: UiText.body.copyWith(color: const Color(0xff555555))),
      );
}

/// Who may use this server. Only for administrators.
class PeoplePage extends StatefulWidget {
  const PeoplePage({super.key, this.load = selfHostedListUsers});

  final Future<List<ServerUser>?> Function() load;

  @override
  State<PeoplePage> createState() => _PeoplePageState();
}

class _PeoplePageState extends State<PeoplePage> {
  List<ServerUser>? _people;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final people = await widget.load();
    if (!mounted) return;
    setState(() {
      _people = people ?? _people;
      _failed = people == null;
    });
    // The role may have been taken away on another device.
    if (people == null) await selfHostedFetchProfile();
    if (mounted && people == null) setState(() {});
  }

  bool _shares(ServerUser p) =>
      p.datasetId != 0 && p.datasetId == cachedServerProfile?.datasetId;

  Future<void> _finish(ServerCallResult result, String done) async {
    if (!mounted) return;
    uiToast(
        context,
        result == ServerCallResult.ok
            ? done.tr()
            : callFailure(result, conflict: 'ui-last-administrator'));
    await _load();
  }

  Future<void> _role(ServerUser p) async => _finish(
      await selfHostedSetUserAdmin(p.id, !p.isAdmin), 'ui-role-changed');

  Future<void> _password(ServerUser p) async {
    final sure = await askUi(context,
        title: 'ui-give-password'.tr(),
        message: 'ui-give-password-q'.tr(args: [p.displayName]),
        confirm: 'ui-give-password'.tr());
    if (sure != true) return;
    final (result, password) = await selfHostedResetUserPassword(p.id);
    if (!mounted) return;
    if (result == ServerCallResult.ok && password != null) {
      await showTemporaryPassword(context, p.displayName, password);
    } else {
      await _finish(result, '');
    }
  }

  Future<void> _delete(ServerUser p) async {
    final sure = await askUi(context,
        title: 'ui-delete-one'.tr(args: [p.displayName]),
        message:
            (_shares(p) ? 'ui-delete-person' : 'ui-delete-person-own').tr(),
        confirm: 'ui-delete'.tr());
    if (sure == true) {
      await _finish(await selfHostedDeleteUser(p.id), 'ui-person-deleted');
    }
  }

  void _menu(ServerUser p) => showUiMenu(context, p.displayName, [
        UiMenuItem((p.isAdmin ? 'ui-make-member' : 'ui-make-admin').tr(),
            () => _role(p),
            detail: (p.isAdmin ? 'ui-make-member-about' : 'ui-make-admin-about')
                .tr()),
        UiMenuItem('ui-give-password'.tr(), () => _password(p),
            detail: 'ui-give-password-about'.tr()),
        UiMenuItem('ui-delete'.tr(), () => _delete(p),
            detail: 'ui-delete-person-about'.tr()),
      ]);

  @override
  Widget build(BuildContext context) {
    final people = _people;
    return UiLayer(
      title: 'ui-people'.tr(),
      rare: [
        if (isAdmin)
          UiRare(Icons.add_rounded,
              text: 'ui-add'.tr(),
              label: 'ui-add-person'.tr(), onTap: () async {
            await UiGo.layer(context, const NewPersonPage());
            await _load();
          }),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!isAdmin)
          UiNothing('ui-administrators-only'.tr())
        else if (people == null && _failed) ...[
          UiNothing('ui-people-failed'.tr()),
          UiQuietAction('ui-try-again'.tr(), onTap: _load),
        ] else ...[
          UiBox(children: [
            if (people == null) const SizedBox(height: 62),
            for (final (i, p) in (people ?? const <ServerUser>[]).indexed)
              UiRow(
                leading: UiIconDisc(
                    letter: p.displayName.characters.first.toUpperCase(),
                    color: const [
                      UiColors.peach,
                      UiColors.mint,
                      UiColors.lilac
                    ][i % 3]),
                title: p.id == cachedServerProfile?.id
                    ? 'ui-you'.tr(args: [p.displayName])
                    : p.displayName,
                subtitle: '${roleName(p.isAdmin)}, '
                    '${(_shares(p) ? 'ui-shared-data' : 'ui-own-data').tr()}',
                onTap: p.id == cachedServerProfile?.id
                    ? () => UiGo.me(context)
                    : () => _menu(p),
              ),
          ]),
          UiExplain('ui-people-explain'.tr()),
        ],
      ]),
    );
  }
}

/// The server cannot show it again, so it does not go away by a stray tap.
Future<void> showTemporaryPassword(
        BuildContext context, String name, String password) =>
    showUiSheet<void>(
      context,
      title: 'ui-temporary-password'.tr(),
      dismissible: false,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text('ui-temporary-password-about'.tr(args: [name]),
                textAlign: TextAlign.center,
                style: UiText.body.copyWith(color: const Color(0xff555555))),
          ),
          Container(
            margin: const EdgeInsets.symmetric(vertical: 16),
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
            decoration: BoxDecoration(
                color: UiColors.mint, borderRadius: BorderRadius.circular(22)),
            child: Row(children: [
              Expanded(
                  child: SelectableText(password,
                      style: UiText.style(21, bold: true, tracking: .04))),
              UiRound(Icons.copy_rounded,
                  label: 'copy'.tr(),
                  size: 48,
                  color: Colors.transparent,
                  onTap: () =>
                      Clipboard.setData(ClipboardData(text: password))),
            ]),
          ),
          UiAction('ui-ok'.tr(), onTap: () => Navigator.pop(context)),
        ],
      ),
    );

class NewPersonPage extends StatefulWidget {
  const NewPersonPage({super.key});

  @override
  State<NewPersonPage> createState() => _NewPersonPageState();
}

class _NewPersonPageState extends State<NewPersonPage> {
  final _name = TextEditingController(), _email = TextEditingController();
  bool _own = false, _admin = false, _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final name = _name.text.trim(), email = _email.text.trim();
    if (name.isEmpty || email.isEmpty) {
      setState(() => _error = 'ui-name-and-email'.tr());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final (result, created) = await selfHostedCreateUser(
        email: email, name: name, shareHousehold: !_own, isAdmin: _admin);
    if (!mounted) return;
    if (created == null) {
      setState(() {
        _busy = false;
        _error = callFailure(result, conflict: 'ui-email-taken');
      });
      return;
    }
    await showTemporaryPassword(context, name, created.temporaryPassword);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: !_busy && (_name.text + _email.text).isNotEmpty,
        builder: (context, back) => UiLayer(
          onBack: back,
          title: 'ui-new-person'.tr(),
          dock: UiAction.dock((_busy ? 'ui-saving' : 'ui-add').tr(),
              onTap: _busy ? null : _add),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    UiField(
                        controller: _name,
                        hint: 'ui-person-name'.tr(),
                        action: TextInputAction.next,
                        onChanged: (_) => setState(() {})),
                    const SizedBox(height: 8),
                    UiField(
                        controller: _email,
                        hint: 'ui-email'.tr(),
                        exact: true,
                        keyboard: TextInputType.emailAddress,
                        onChanged: (_) => setState(() {})),
                    UiFieldError(_error),
                  ],
                ),
              ),
              UiBox(title: 'ui-which-money'.tr(), children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: UiPair(('ui-shared-money'.tr(), 'ui-own-money'.tr()),
                      second: _own,
                      onChanged: (own) => setState(() => _own = own)),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                      (_own ? 'ui-own-money-about' : 'ui-shared-money-about')
                          .tr(),
                      style: UiText.small),
                ),
              ]),
              UiBox(children: [
                UiRow(
                  title: 'ui-administrator'.tr(),
                  subtitle: 'ui-make-admin-about'.tr(),
                  toggled: _admin,
                  onTap: () => setState(() => _admin = !_admin),
                ),
              ]),
            ],
          ),
        ),
      );
}
