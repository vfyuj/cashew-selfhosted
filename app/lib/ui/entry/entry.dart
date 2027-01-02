import 'dart:async';

import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What went wrong, for a person. [invalid] and [conflict] are translation
/// keys for what those two mean in the place that asks.
String callFailure(ServerCallResult result,
        {String invalid = 'ui-wrong-login',
        String conflict = 'ui-several-names'}) =>
    switch (result) {
      ServerCallResult.ok => '',
      ServerCallResult.invalidCredentials => invalid,
      ServerCallResult.conflict => conflict,
      ServerCallResult.tooMany => 'ui-too-many',
      ServerCallResult.unreachable => 'ui-no-answer',
      ServerCallResult.forbidden => 'ui-administrators-only',
      ServerCallResult.validationError => 'ui-check-fields',
      ServerCallResult.serverError => 'ui-server-error',
    }
        .tr();

/// The screens before the household's data: three cards on the black base and
/// a white sheet that asks for one thing.
class EntryScene extends StatelessWidget {
  const EntryScene(
      {super.key, required this.title, this.text, this.children = const []});

  final String title;
  final String? text;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Theme(
      data: uiTheme(),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.white,
            systemNavigationBarIconBrightness: Brightness.dark),
        child: Scaffold(
          backgroundColor: UiColors.base,
          resizeToAvoidBottomInset: false,
          body: Padding(
            padding: EdgeInsets.only(bottom: keyboard),
            child: LayoutBuilder(
              builder: (context, box) {
                final wide = box.maxWidth >= UiShape.wide;
                return Flex(
                    direction: wide ? Axis.horizontal : Axis.vertical,
                    children: [
                      Expanded(child: ClipRect(child: _Cards(wide: wide))),
                      ConstrainedBox(
                        constraints: wide
                            ? BoxConstraints.tightFor(
                                width: 460, height: box.maxHeight)
                            : BoxConstraints(
                                maxHeight: box.maxHeight -
                                    MediaQuery.paddingOf(context).top -
                                    8),
                        child: _sheet(context, wide),
                      ),
                    ]);
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _sheet(BuildContext context, bool wide) => Material(
        color: UiColors.sheet,
        borderRadius: wide
            ? const BorderRadius.horizontal(
                left: Radius.circular(UiShape.sheetRadius))
            : const BorderRadius.vertical(
                top: Radius.circular(UiShape.sheetRadius)),
        clipBehavior: Clip.antiAlias,
        child: Align(
          heightFactor: wide ? null : 1,
          child: SingleChildScrollView(
            padding: wide
                ? const EdgeInsets.symmetric(horizontal: 36, vertical: 40)
                : EdgeInsets.fromLTRB(
                    16, 28, 16, 30 + MediaQuery.paddingOf(context).bottom),
            child: AnimatedSize(
              duration: UiMotion.of(context, UiMotion.quick),
              curve: UiMotion.curve,
              alignment: Alignment.topCenter,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(title,
                            style: UiText.style(30,
                                bold: true, height: 1.15, tracking: -.02))),
                  ),
                  if (text != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
                      child: Text(text!,
                          style: UiText.body
                              .copyWith(color: const Color(0xff555555))),
                    ),
                  const SizedBox(height: 20),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      );
}

class _Cards extends StatelessWidget {
  const _Cards({required this.wide});

  final bool wide;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: OverflowBox(
          maxHeight: double.infinity,
          child: Transform.translate(
            offset: const Offset(0, 20),
            child: Stack(alignment: Alignment.center, children: [
              for (final (color, y, turn) in const [
                (UiColors.mint, -72.0, -9.0),
                (UiColors.accountLilac, -34.0, 5.0),
                (UiColors.dark, 0.0, -3.0),
              ])
                Transform.translate(
                  offset: Offset(0, y),
                  child: Transform.rotate(
                    angle: turn * 3.14159 / 180,
                    child: SizedBox(
                      width: wide ? 340 : 270,
                      child: RayCard(
                          tone: UiTone.of(color),
                          child: const SizedBox(width: double.infinity)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
      );
}

enum EntryStep { address, asking, signIn, setup, unreachable }

/// Which server, and who. Shown while nobody is signed in.
class EntryPage extends StatefulWidget {
  const EntryPage({
    super.key,
    this.own,
    this.ask = selfHostedSetupState,
    this.signIn = selfHostedLoginDetailed,
    this.setup = selfHostedSetup,
    this.done = connectLedger,
  });

  /// The server the web application came from, so there is nothing to choose.
  final String? own;

  /// True: nobody has an account there yet. Null: no answer.
  final Future<bool?> Function(String url) ask;
  final Future<ServerCallResult> Function(
      {required String serverUrl,
      required String email,
      required String password}) signIn;
  final Future<ServerCallResult> Function(
      {required String serverUrl,
      required String email,
      required String name,
      required String password}) setup;
  final Future<void> Function() done;

  @override
  State<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<EntryPage> {
  /// The session the server no longer accepts, if that is why we are here.
  final _expired = selfHostedSession;

  late final _url = TextEditingController(
      text: widget.own ??
          _expired?.serverUrl ??
          (appStateSettings['serverUrl'] as String? ?? ''));
  late final _login = TextEditingController(text: _expired?.email ?? '');
  final _name = TextEditingController(), _password = TextEditingController();

  late EntryStep _step = _expired != null
      ? EntryStep.signIn
      : widget.own != null
          ? EntryStep.asking
          : EntryStep.address;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (_step == EntryStep.asking) scheduleMicrotask(_ask);
  }

  @override
  void dispose() {
    for (final field in [_url, _login, _name, _password]) {
      field.dispose();
    }
    super.dispose();
  }

  String get _host {
    final uri = Uri.tryParse(_url.text.trim());
    return uri == null || uri.host.isEmpty ? _url.text.trim() : uri.host;
  }

  Future<void> _ask() async {
    if (_busy) return;
    final from = _step;
    if (from == EntryStep.address) {
      var address = _url.text.trim();
      if (address.isEmpty) {
        setState(() => _error = 'ui-enter-address'.tr());
        return;
      }
      if (!address.contains('://')) _url.text = address = 'https://$address';
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final empty = await widget.ask(_url.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (empty != null) {
        _step = empty ? EntryStep.setup : EntryStep.signIn;
      } else if (from == EntryStep.address) {
        _error = 'ui-no-server-there'.tr();
      } else {
        _step = EntryStep.unreachable;
      }
    });
  }

  Future<void> _enter() async {
    if (_busy) return;
    final setup = _step == EntryStep.setup;
    final login = _login.text.trim(), password = _password.text;
    final wrong = setup && _name.text.trim().isEmpty || login.isEmpty
        ? 'ui-fill-in'
        : password.isEmpty
            ? 'ui-enter-password'
            : setup && password.length < 8
                ? 'ui-short-password'
                : null;
    if (wrong != null) {
      setState(() => _error = wrong.tr());
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = setup
        ? await widget.setup(
            serverUrl: _url.text,
            email: login,
            name: _name.text.trim(),
            password: password)
        : await widget.signIn(
            serverUrl: _url.text, email: login, password: password);
    if (!mounted) return;
    if (result == ServerCallResult.ok) {
      // The password manager offers to save only while the fields are there.
      FocusManager.instance.primaryFocus?.unfocus();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      TextInput.finishAutofillContext();
      await widget.done();
      return;
    }
    setState(() {
      _busy = false;
      // Someone else has created the first account meanwhile.
      if (setup &&
          (result == ServerCallResult.conflict ||
              result == ServerCallResult.forbidden)) {
        _step = EntryStep.signIn;
      }
      _error = callFailure(result,
          conflict: setup ? 'ui-already-set-up' : 'ui-several-names');
    });
  }

  void _otherServer() => setState(() {
        _error = null;
        _password.clear();
        _step = EntryStep.address;
      });

  Widget _field(TextEditingController text, String hint,
          {bool hidden = false,
          bool exact = true,
          bool last = false,
          TextInputType? keyboard,
          List<String> autofill = const []}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: UiField(
            controller: text,
            hint: hint,
            color: UiColors.page,
            hidden: hidden,
            exact: exact,
            maxLines: 1,
            keyboard: keyboard,
            autofill: autofill,
            action: last ? TextInputAction.go : TextInputAction.next,
            onSubmitted: last
                ? (_) => _step == EntryStep.address ? _ask() : _enter()
                : null),
      );

  @override
  Widget build(BuildContext context) {
    final other = widget.own != null
        ? null
        : UiQuietAction('ui-other-server'.tr(), onTap: _otherServer);
    Widget main(String key, VoidCallback go) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: UiAction((_busy ? 'ui-one-moment' : key).tr(),
              onTap: _busy ? null : go),
        );
    return switch (_step) {
      EntryStep.asking => EntryScene(title: 'ui-connecting'.tr()),
      EntryStep.address => EntryScene(
          title: 'ui-connect-server'.tr(),
          text: 'ui-connect-server-about'.tr(),
          children: [
            _field(_url, 'https://', last: true, keyboard: TextInputType.url),
            UiFieldError(_error),
            main('ui-continue', _ask),
          ],
        ),
      EntryStep.unreachable => EntryScene(
          title: 'ui-server-silent'.tr(),
          text: 'ui-server-silent-about'.tr(),
          children: [
            main('ui-try-again', _ask),
            if (other != null) other,
          ],
        ),
      EntryStep.signIn => EntryScene(
          key: const ValueKey('sign-in'),
          title: (_expired == null ? 'ui-welcome-back' : 'ui-enter-again').tr(),
          text: _expired == null ? _host : 'ui-enter-again-about'.tr(),
          children: [
            AutofillGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: Column(children: [
                _field(_login, 'ui-name-or-email'.tr(),
                    autofill: const [AutofillHints.username]),
                _field(_password, 'ui-password'.tr(),
                    hidden: true,
                    last: true,
                    autofill: const [AutofillHints.password]),
              ]),
            ),
            UiFieldError(_error),
            main('ui-sign-in', _enter),
            if (other != null) other,
          ],
        ),
      EntryStep.setup => EntryScene(
          key: const ValueKey('setup'),
          title: 'ui-server-empty'.tr(),
          text: 'ui-server-empty-about'.tr(),
          children: [
            AutofillGroup(
              onDisposeAction: AutofillContextAction.cancel,
              child: Column(children: [
                _field(_name, 'ui-person-name'.tr(), exact: false),
                _field(_login, 'ui-email'.tr(),
                    keyboard: TextInputType.emailAddress,
                    autofill: const [AutofillHints.username]),
                _field(_password, 'ui-password-from-8'.tr(),
                    hidden: true,
                    last: true,
                    autofill: const [AutofillHints.newPassword]),
              ]),
            ),
            UiFieldError(_error),
            main('ui-create', _enter),
            if (other != null) other,
          ],
        ),
    };
  }
}

/// Signed in, but the household's data is not here yet, or cannot be.
class EntryWaiting extends StatelessWidget {
  const EntryWaiting(this.state, {super.key});

  final ConnectionStateLedger state;

  @override
  Widget build(BuildContext context) {
    if (state == ConnectionStateLedger.checking) {
      return EntryScene(title: 'ui-connecting'.tr());
    }
    final (title, text) = switch (state) {
      ConnectionStateLedger.migration => ('ui-server-busy', 'ledger-migration'),
      ConnectionStateLedger.conflict => ('ui-not-opened', 'ledger-conflict'),
      ConnectionStateLedger.unknown => ('ui-not-opened', 'ledger-unknown'),
      ConnectionStateLedger.invalid => ('ui-not-opened', 'ui-server-error'),
      _ => ('ui-server-silent', 'ui-server-silent-about'),
    };
    return EntryScene(title: title.tr(), text: text.tr(), children: [
      UiAction('ui-try-again'.tr(), onTap: connectLedger),
      const SizedBox(height: 4),
      UiQuietAction('ui-sign-out'.tr(), onTap: () async {
        await selfHostedLogout();
        await disconnectLedger();
      }),
    ]);
  }
}

/// Over everything until the device has recognised its owner.
class EntryLock extends StatelessWidget {
  const EntryLock({super.key, this.failed = false, required this.onUnlock});

  /// The device cannot check anyone at the moment.
  final bool failed;
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) {
    final name = (appStateSettings['username'] as String? ?? '').trim();
    return EntryScene(
      title: name.isEmpty ? 'Cashew' : name,
      text: failed ? 'ui-lock-unavailable'.tr() : null,
      children: [
        UiAction('ui-unlock'.tr(), onTap: onUnlock),
        const SizedBox(height: 4),
        UiQuietAction('ui-enter-with-password'.tr(), onTap: () async {
          await updateSettings('requireAuth', false, updateGlobalState: false);
          await selfHostedLogout();
          await disconnectLedger();
        }),
      ],
    );
  }
}
