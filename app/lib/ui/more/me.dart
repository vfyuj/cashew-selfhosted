import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/entry/entry.dart' show callFailure;
import 'package:cashew_selfhosted/ui/more/more.dart';
import 'package:cashew_selfhosted/ui/more/settings.dart' show RowValue;
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// This person's own account on the server.
class MePage extends StatefulWidget {
  const MePage({super.key});

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  Future<void> _name() async {
    final name = await askText(context,
        title: 'ui-greeting-name'.tr(),
        hint: 'ui-person-name'.tr(),
        action: 'ui-save'.tr(),
        initial: personName);
    if (name == null || name == personName || !mounted) return;
    // People also sign in with this name, so the server has to know it.
    final result = await selfHostedUpdateProfile(name: name);
    if (!mounted) return;
    if (result != ServerCallResult.ok) {
      uiToast(context, callFailure(result));
      return;
    }
    await uiSetting(context,
        () => updateSettings('username', name, updateGlobalState: true));
    if (mounted) setState(() {});
  }

  Future<void> _email() async {
    final email = await askText(context,
        title: 'ui-email'.tr(),
        hint: 'ui-email'.tr(),
        action: 'ui-save'.tr(),
        exact: true,
        initial: cachedServerProfile?.email ?? '');
    if (email == null || email == cachedServerProfile?.email || !mounted) {
      return;
    }
    final result = await selfHostedUpdateProfile(email: email);
    if (!mounted) return;
    uiToast(
        context,
        result == ServerCallResult.ok
            ? 'ui-saved'.tr()
            : callFailure(result, conflict: 'ui-email-taken'));
    setState(() {});
  }

  Future<void> _leave() async {
    final sure = await askUi(context,
        title: 'ui-sign-out-q'.tr(),
        message: 'ui-sign-out-about'.tr(),
        confirm: 'ui-sign-out'.tr());
    if (sure != true) return;
    await selfHostedLogout();
    await disconnectLedger();
  }

  @override
  Widget build(BuildContext context) => UiLayer(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: PersonCard(roleName(isAdmin)),
          ),
          UiBox(children: [
            UiRow(
                title: 'ui-greeting-name'.tr(),
                trailing: RowValue(personName),
                onTap: _name),
            UiRow(
                title: 'ui-email'.tr(),
                trailing: RowValue(cachedServerProfile?.email ?? ''),
                onTap: _email),
            UiRow(
                title: 'ui-change-password'.tr(),
                subtitle: 'ui-change-password-about'.tr(),
                onTap: () => showUiSheet<void>(context,
                    title: 'ui-new-password'.tr(),
                    builder: (_) => _NewPassword(page: context))),
            UiRow(title: 'ui-server'.tr(), trailing: RowValue(serverHost)),
          ]),
          UiBox(children: [
            UiRow(
                title: 'ui-sign-out'.tr(),
                subtitle: 'ui-data-stays'.tr(),
                onTap: _leave),
          ]),
        ]),
      );
}

class _NewPassword extends StatefulWidget {
  const _NewPassword({required this.page});

  /// Where to say that it is done.
  final BuildContext page;

  @override
  State<_NewPassword> createState() => _NewPasswordState();
}

class _NewPasswordState extends State<_NewPassword> {
  final _old = TextEditingController(), _new = TextEditingController();
  final _login = TextEditingController(text: cachedServerProfile?.email ?? '');
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final field in [_old, _new, _login]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _change() async {
    if (_busy) return;
    if (_old.text.isEmpty || _new.text.length < 8) {
      setState(() => _error =
          (_old.text.isEmpty ? 'ui-enter-password' : 'ui-short-password').tr());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await selfHostedChangePassword(
        currentPassword: _old.text, newPassword: _new.text);
    if (!mounted) return;
    if (result == ServerCallResult.ok) {
      TextInput.finishAutofillContext();
      Navigator.pop(context);
      if (widget.page.mounted) {
        uiToast(widget.page, 'ui-password-changed'.tr());
      }
      return;
    }
    setState(() {
      _busy = false;
      _error = callFailure(result, invalid: 'ui-wrong-current-password');
    });
  }

  @override
  Widget build(BuildContext context) => AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Without a login in the form a password manager saves a second
          // entry instead of updating the one it has.
          Offstage(
              child: UiField(
                  controller: _login,
                  hint: '',
                  fixed: true,
                  autofill: const [AutofillHints.username])),
          UiField(
              controller: _old,
              hint: 'ui-current-password'.tr(),
              color: UiColors.page,
              hidden: true,
              autofocus: true,
              autofill: const [AutofillHints.password],
              action: TextInputAction.next),
          const SizedBox(height: 8),
          UiField(
              controller: _new,
              hint: 'ui-password-from-8'.tr(),
              color: UiColors.page,
              hidden: true,
              autofill: const [AutofillHints.newPassword],
              onSubmitted: (_) => _change()),
          UiFieldError(_error),
          const SizedBox(height: 12),
          UiAction((_busy ? 'ui-saving' : 'ui-change-it').tr(),
              onTap: _busy ? null : _change),
        ]),
      );
}
