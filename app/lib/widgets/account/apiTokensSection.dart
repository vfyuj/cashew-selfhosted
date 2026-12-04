import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/account/accountForm.dart';
import 'package:cashew_selfhosted/widgets/account/accountSheets.dart';
import 'package:cashew_selfhosted/widgets/button.dart';
import 'package:cashew_selfhosted/widgets/framework/popupFramework.dart';
import 'package:cashew_selfhosted/widgets/globalSnackbar.dart';
import 'package:cashew_selfhosted/widgets/iconButtonScaled.dart';
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/openSnackbar.dart';
import 'package:cashew_selfhosted/widgets/settingsContainers.dart';
import 'package:cashew_selfhosted/widgets/textInput.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Agent access: the signed-in user's API tokens for the server's `/mcp`
/// endpoint. See specs/10-mcp-server.md, "Auth: per-user API tokens".
///
/// Every signed-in user gets this, not just administrators -- a token is
/// scoped to its owner's own data. The list loads inline and a failure only
/// shows a line here, never blocking the rest of the account page
/// (specs/01-local-first-invariant.md).
class ApiTokensSection extends StatefulWidget {
  const ApiTokensSection({super.key});

  @override
  State<ApiTokensSection> createState() => _ApiTokensSectionState();
}

class _ApiTokensSectionState extends State<ApiTokensSection> {
  List<ApiToken>? tokens;
  bool loading = false;
  String? errorText;

  String get _mcpUrl => "${selfHostedSession?.serverUrl ?? ""}/mcp";

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      errorText = null;
    });
    final (result, loaded) = await selfHostedListApiTokens();
    if (!mounted) return;
    setState(() {
      loading = false;
      if (loaded != null) {
        tokens = loaded;
      } else {
        errorText = result == ServerCallResult.invalidCredentials
            ? "session-expired-sign-in-again".tr()
            : "could-not-load-api-tokens".tr();
      }
    });
  }

  Future<void> _createToken() async {
    await openBottomSheet(
      context,
      popupWithKeyboard: true,
      PopupFramework(
        title: "create-api-token".tr(),
        child: CreateApiTokenForm(mcpUrl: _mcpUrl, onCreated: _load),
      ),
    );
  }

  Future<void> _revokeToken(ApiToken token) async {
    await openPopup(
      context,
      title: "revoke-api-token".tr(),
      description: "revoke-api-token-description".tr(
        namedArgs: {"name": token.name},
      ),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.delete_outlined
          : Icons.delete_rounded,
      onCancelLabel: "cancel".tr(),
      onCancel: () => popRoute(context),
      onSubmitLabel: "revoke".tr(),
      onSubmit: () async {
        popRoute(context);
        final result = await selfHostedDeleteApiToken(token.id);
        if (!mounted) return;
        if (result != ServerCallResult.ok) {
          openSnackbar(SnackbarMessage(
            title: messageForServerCallResult(result),
            icon: Icons.error_rounded,
          ));
          return;
        }
        openSnackbar(SnackbarMessage(
          title: "api-token-revoked".tr(),
          icon: appStateSettings["outlinedIcons"]
              ? Icons.delete_outlined
              : Icons.delete_rounded,
        ));
        await _load();
      },
    );
  }

  String _descriptionFor(ApiToken token) => "api-token-details".tr(namedArgs: {
        "access": token.canWrite
            ? "api-token-read-write".tr()
            : "api-token-read-only".tr(),
        "created": getWordedDateShort(token.createdAt.toLocal(),
            includeYear: true),
        "lastUsed": token.lastUsedAt == null
            ? "api-token-never-used".tr()
            : getWordedDateShort(token.lastUsedAt!.toLocal(),
                includeYear: true),
      });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 15),
        SettingsHeader(title: "agent-access".tr()),
        Padding(
          padding:
              const EdgeInsetsDirectional.symmetric(horizontal: 18, vertical: 5),
          child: TextFont(
            text: "agent-access-description".tr(),
            fontSize: 14,
            maxLines: 4,
            textColor: getColor(context, "textLight"),
          ),
        ),
        SettingsContainer(
          title: "mcp-server-url".tr(),
          description: _mcpUrl,
          icon: appStateSettings["outlinedIcons"]
              ? Icons.link_outlined
              : Icons.link_rounded,
          onTap: () => copyToClipboard(_mcpUrl),
          afterWidget: Icon(
            appStateSettings["outlinedIcons"]
                ? Icons.copy_outlined
                : Icons.copy_rounded,
            size: 20,
          ),
        ),
        if (loading && tokens == null)
          const Padding(
            padding: EdgeInsetsDirectional.symmetric(vertical: 20),
            child: Center(
              // Inline, never a blocking overlay.
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        else if (errorText != null) ...[
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 18, vertical: 10),
            child: TextFont(
              text: errorText!,
              textAlign: TextAlign.center,
              textColor: getColor(context, "textLight"),
              maxLines: 3,
            ),
          ),
          SettingsContainer(
            title: "try-again".tr(),
            icon: appStateSettings["outlinedIcons"]
                ? Icons.refresh_outlined
                : Icons.refresh_rounded,
            onTap: _load,
          ),
        ] else if (tokens?.isEmpty ?? true)
          Padding(
            padding: const EdgeInsetsDirectional.symmetric(
                horizontal: 18, vertical: 10),
            child: TextFont(
              text: "no-api-tokens".tr(),
              textAlign: TextAlign.center,
              textColor: getColor(context, "textLight"),
            ),
          )
        else
          for (final token in tokens!)
            SettingsContainer(
              title: token.name,
              description: _descriptionFor(token),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.smart_toy_outlined
                  : Icons.smart_toy_rounded,
              afterWidget: IconButtonScaled(
                tooltip: "revoke".tr(),
                iconData: appStateSettings["outlinedIcons"]
                    ? Icons.delete_outlined
                    : Icons.delete_rounded,
                iconSize: 20,
                scale: 1.4,
                onTap: () => _revokeToken(token),
              ),
            ),
        Padding(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 18, vertical: 10),
          child: Button(
            label: "create-api-token".tr(),
            icon: appStateSettings["outlinedIcons"]
                ? Icons.add_outlined
                : Icons.add_rounded,
            onTap: _createToken,
          ),
        ),
      ],
    );
  }
}

/// Shows a freshly-created token exactly once.
///
/// Not dismissible by tapping outside: the server only keeps a hash, so a
/// stray tap would lose the token for good.
Future<void> _showNewApiToken(
    BuildContext context, String mcpUrl, String token) async {
  await openPopupCustom(
    context,
    title: "new-api-token".tr(),
    barrierDismissible: false,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFont(
          text: "new-api-token-description".tr(namedArgs: {"url": mcpUrl}),
          textAlign: TextAlign.center,
          fontSize: 15,
          maxLines: 5,
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsetsDirectional.symmetric(
              horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: getColor(context, "lightDarkAccentHeavy"),
            borderRadius: BorderRadius.circular(12),
          ),
          child: SelectableText(
            token,
            textAlign: TextAlign.center,
            // Colour and decoration set explicitly: the popup has no Material
            // ancestor, so without them Flutter's red, underlined fallback
            // style shows through.
            style: TextStyle(
              fontFamily: "monospace",
              fontSize: 15,
              color: getColor(context, "black"),
              decoration: TextDecoration.none,
            ),
          ),
        ),
        const SizedBox(height: 8),
        TextFont(
          text: "api-token-shown-once".tr(),
          textAlign: TextAlign.center,
          fontSize: 13,
          maxLines: 4,
          textColor: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: 16),
        Button(
          label: "copy".tr(),
          icon: appStateSettings["outlinedIcons"]
              ? Icons.copy_outlined
              : Icons.copy_rounded,
          // The snackbar would otherwise echo the secret on screen again.
          onTap: () => copyToClipboard(token,
              customSnackbarDescription: "api-token-copied".tr()),
        ),
        const SizedBox(height: 10),
        Button(
          label: "done".tr(),
          onTap: () => popRoute(context),
        ),
      ],
    ),
  );
}

@visibleForTesting
class CreateApiTokenForm extends StatefulWidget {
  const CreateApiTokenForm(
      {required this.mcpUrl, required this.onCreated, super.key});
  final String mcpUrl;
  final Future<void> Function() onCreated;

  @override
  State<CreateApiTokenForm> createState() => _CreateApiTokenFormState();
}

class _CreateApiTokenFormState extends State<CreateApiTokenForm>
    with AccountFormState {
  final TextEditingController nameController = TextEditingController();

  bool readOnly = true;

  @override
  void dispose() {
    nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() => submitForm(() async {
        final name = nameController.text.trim();
        if (name.isEmpty) return "api-token-name-required".tr();

        final (result, created) =
            await selfHostedCreateApiToken(name: name, canWrite: !readOnly);
        if (result == ServerCallResult.validationError) {
          return "api-token-name-required".tr();
        }
        if (result != ServerCallResult.ok || created?.token == null) {
          return messageForServerCallResult(result);
        }

        // Same order as the add-user form: show the secret from this form's
        // still-mounted context, then pop the sheet.
        await _showNewApiToken(context, widget.mcpUrl, created!.token!);
        if (mounted) popRoute(context);
        await widget.onCreated();
        return null;
      });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFont(
          text: "create-api-token-description".tr(),
          fontSize: 14,
          maxLines: 4,
        ),
        const SizedBox(height: 15),
        TextInput(
          labelText: "api-token-name".tr(),
          controller: nameController,
          textInputAction: TextInputAction.done,
          padding: EdgeInsetsDirectional.zero,
          autoFocus: true,
          maxLength: 100,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 10),
        SettingsContainerSwitch(
          title: "api-token-read-only".tr(),
          description: "api-token-read-only-description".tr(),
          initialValue: readOnly,
          // A block body on purpose: the switch reads a returned `false` as a
          // veto, which is what `=> readOnly = value` returns when switching
          // off -- the switch then stays on while a read-write token is sent.
          onSwitched: (value) {
            setState(() => readOnly = value);
          },
          enableBorderRadius: true,
          isOutlined: true,
        ),
        AccountFormError(errorText),
        const SizedBox(height: 20),
        Button(
            label: "create-api-token".tr(), disabled: submitting, onTap: _submit),
      ],
    );
  }
}
