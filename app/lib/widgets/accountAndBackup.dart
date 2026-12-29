import 'dart:async';
import 'package:cashew_selfhosted/main.dart';
import 'package:cashew_selfhosted/pages/accountsPage.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/navigationFramework.dart';
import 'package:cashew_selfhosted/widgets/navigationSidebar.dart';
import 'package:cashew_selfhosted/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void refreshUIAfterLoginChange() {
  sidebarStateKey.currentState?.refreshState();
  accountsPageStateKey.currentState?.refreshState();
  settingsAccountLoginButtonKey.currentState?.refreshState();
}

Future<bool> signInAndSync(BuildContext context,
    {required dynamic Function() next}) async {
  if (selfHostedSession == null) {
    await Navigator.of(context).push(
      // isPushedRoute so a successful sign-in closes this route and lets the
      // await below resolve. Without it the caller waits forever.
      MaterialPageRoute(builder: (context) => AccountsPage(isPushedRoute: true)),
    );
    next();
    return selfHostedSession != null;
  }
  bool result = await syncAfterLogin(context);
  next();
  return result;
}

Future<bool> syncAfterLogin(BuildContext context) async {
  loadingIndeterminateKey.currentState?.setVisibility(true);
  try {
    await runLiveSyncCycle();
    loadingIndeterminateKey.currentState?.setVisibility(true);

    loadingIndeterminateKey.currentState?.setVisibility(false);
    return true;
  } catch (e) {
    print("Error syncing data after login!");
    print(e.toString());
    loadingIndeterminateKey.currentState?.setVisibility(false);
    return false;
  }
}

class AccountLoginButton extends StatefulWidget {
  const AccountLoginButton({
    super.key,
    this.navigationSidebarButton = false,
    this.isButtonSelected = false,
    this.isOutlinedButton = true,
    this.forceButtonName,
  });
  final bool navigationSidebarButton;
  final bool isButtonSelected;
  final bool isOutlinedButton;
  final String? forceButtonName;

  @override
  State<AccountLoginButton> createState() =>
      AccountLoginButtonState();
}

class AccountLoginButtonState extends State<AccountLoginButton> {
  void refreshState() {
    setState(() {});
  }

  void openPage({VoidCallback? onNext}) {
    if (widget.navigationSidebarButton) {
      // currentState is null when PageNavigationFramework isn't mounted --
      // during onboarding and the first-run wizard. Force-unwrapping it here
      // used to throw instead of doing nothing.
      pageNavigationFrameworkKey.currentState
          ?.changePage(8, switchNavbar: true);
      appStateKey.currentState?.refreshAppState();
    } else {
      if (onNext != null) onNext();
    }
  }

  void loginWithSync({VoidCallback? onNext}) {
    signInAndSync(
      widget.navigationSidebarButton
          ? navigatorKey.currentContext ?? context
          : context,
      next: () {
        setState(() {});
        openPage(onNext: onNext);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.navigationSidebarButton == true) {
      return AnimatedSwitcher(
        duration: Duration(milliseconds: 600),
        child: selfHostedSession == null
            ? NavigationSidebarButton(
                key: ValueKey("login"),
                label: "login".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.cloud_outlined
                    : Icons.cloud_rounded,
                onTap: loginWithSync,
                isSelected: false,
              )
            : NavigationSidebarButton(
                key: ValueKey("user"),
                label: selfHostedSession!.email,
                icon: widget.forceButtonName == null
                    ? appStateSettings["outlinedIcons"]
                        ? Icons.person_outlined
                        : Icons.person_rounded
                    : appStateSettings["outlinedIcons"]
                        ? Icons.cloud_outlined
                        : Icons.cloud_rounded,
                iconScale: widget.forceButtonName == null ? 1 : 0.87,
                onTap: openPage,
                isSelected: widget.isButtonSelected,
              ),
      );
    }
    return selfHostedSession == null
        ? SettingsContainerOpenPage(
            openPage: AccountsPage(),
            isOutlined: widget.isOutlinedButton,
            onTap: (openContainer) {
              loginWithSync(onNext: openContainer);
            },
            title: widget.forceButtonName ?? "login".tr(),
            icon: appStateSettings["outlinedIcons"]
                ? Icons.cloud_outlined
                : Icons.cloud_rounded,
          )
        : SettingsContainerOpenPage(
            openPage: AccountsPage(),
            title: widget.forceButtonName ??
                cachedServerProfile?.displayName ??
                selfHostedSession!.email,
            icon: widget.forceButtonName == null
                ? appStateSettings["outlinedIcons"]
                    ? Icons.person_outlined
                    : Icons.person_rounded
                : appStateSettings["outlinedIcons"]
                    ? Icons.cloud_outlined
                    : Icons.cloud_rounded,
            isOutlined: widget.isOutlinedButton,
          );
  }
}
