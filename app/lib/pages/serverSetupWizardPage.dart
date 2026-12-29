import '../struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/languageMap.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/account/serverCredentialsForm.dart';
import 'package:cashew_selfhosted/widgets/button.dart';
import 'package:cashew_selfhosted/widgets/textInput.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:cashew_selfhosted/widgets/viewAllTransactionsButton.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum _WizardStep {
  /// Native builds: ask which server to talk to.
  serverUrl,

  /// Asking the server whether it has any accounts yet.
  probing,

  /// It has none -- this person is creating the administrator account.
  setup,

  /// It already has accounts -- sign in to an existing one.
  signIn,

  unreachable,
}

class ServerSetupWizardPage extends StatefulWidget {
  const ServerSetupWizardPage({super.key});

  @override
  State<ServerSetupWizardPage> createState() => _ServerSetupWizardPageState();
}

class _ServerSetupWizardPageState extends State<ServerSetupWizardPage> {
  late final TextEditingController serverUrlController = TextEditingController(
      text: kIsWeb
          ? Uri.base.origin
          : (appStateSettings["serverUrl"] ?? "").toString());

  late _WizardStep step = kIsWeb ? _WizardStep.probing : _WizardStep.serverUrl;
  bool showAdvancedServerUrl = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      // On web the app is served from its own API's origin, so there is nothing
      // to ask. Launched off the first frame rather than awaited in build() --
      // the UI must paint from local state with no network on the critical path.
      Future.microtask(_probe);
    }
  }

  @override
  void dispose() {
    serverUrlController.dispose();
    super.dispose();
  }

  Future<void> _probe() async {
    setState(() => step = _WizardStep.probing);
    final needsSetup = await selfHostedSetupState(serverUrlController.text);
    if (!mounted) return;
    setState(() {
      step = needsSetup == null
          ? _WizardStep.unreachable
          : needsSetup
              ? _WizardStep.setup
              : _WizardStep.signIn;
    });
  }

  Future<void> _finishAfterAuth() => connectLedger();

  Widget _heading(String title, String description) {
    return Column(
      children: [
        TextFont(
          text: title,
          fontSize: 26,
          fontWeight: FontWeight.bold,
          textAlign: TextAlign.center,
          maxLines: 4,
        ),
        const SizedBox(height: 10),
        TextFont(
          text: description,
          fontSize: 15,
          textAlign: TextAlign.center,
          maxLines: 8,
        ),
        const SizedBox(height: 25),
      ],
    );
  }

  Widget _serverUrlStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading("connect-to-your-server".tr(),
            "connect-to-your-server-description".tr(namedArgs: {"app": globalAppName})),
        TextInput(
          labelText: "server-url".tr(),
          controller: serverUrlController,
          keyboardType: TextInputType.url,
          textCapitalization: TextCapitalization.none,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          padding: EdgeInsetsDirectional.zero,
          onSubmitted: (_) => _probe(),
        ),
        const SizedBox(height: 20),
        Button(label: "continue".tr(), onTap: _probe),
      ],
    );
  }

  Widget _probingStep() {
    return Column(
      children: [
        const SizedBox(height: 20),
        const CircularProgressIndicator(),
        const SizedBox(height: 20),
        TextFont(
          text: "checking-server".tr(),
          fontSize: 15,
          textAlign: TextAlign.center,
          maxLines: 3,
        ),
      ],
    );
  }

  Widget _unreachableStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading("server-unreachable".tr(), "server-unreachable-description".tr()),
        Button(label: "try-again".tr(), onTap: _probe),
        const SizedBox(height: 12),
        LowKeyButton(
          onTap: () => setState(() {
            showAdvancedServerUrl = true;
            step = _WizardStep.serverUrl;
          }),
          text: "change-server-url".tr(),
        ),
      ],
    );
  }

  Widget _credentialsStep() {
    final isSetup = step == _WizardStep.setup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          isSetup ? "set-up-this-server".tr() : "sign-in-to-server".tr(),
          isSetup
              ? "set-up-this-server-description".tr()
              : "sign-in-to-server-description".tr(),
        ),
        ServerCredentialsForm(
          // Rebuilt when the mode flips, so controllers and autofill state
          // don't carry across between setup and sign-in.
          key: ValueKey(isSetup),
          mode: isSetup ? ServerAuthMode.setup : ServerAuthMode.signIn,
          initialServerUrl: serverUrlController.text,
          showServerUrlField: !kIsWeb && showAdvancedServerUrl,
          // Syncing here can reach restartAppPopup, which dims and disables the
          // UI -- unusable on a screen with no navigation. The main app runs
          // the cloud functions on its first mount anyway.
          runSyncAfterLogin: false,
          onSuccess: _finishAfterAuth,
          onSetupUnavailable: () {
            if (mounted) setState(() => step = _WizardStep.signIn);
          },
        ),
      ],
    );
  }

  Widget _currentStep() {
    switch (step) {
      case _WizardStep.serverUrl:
        return _serverUrlStep();
      case _WizardStep.probing:
        return _probingStep();
      case _WizardStep.unreachable:
        return _unreachableStep();
      case _WizardStep.setup:
      case _WizardStep.signIn:
        return _credentialsStep();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // Opaque, so it covers the sidebar and the page navigator behind it.
      backgroundColor: Theme.of(context).colorScheme.background,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 25, vertical: 30),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    appStateSettings["outlinedIcons"]
                        ? Icons.cloud_outlined
                        : Icons.cloud_rounded,
                    size: 55,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 20),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 250),
                    curve: Curves.easeInOutCubicEmphasized,
                    child: _currentStep(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
