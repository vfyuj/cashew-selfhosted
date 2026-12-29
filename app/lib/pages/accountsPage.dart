import '../struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/account/accountProfileSection.dart';
import 'package:cashew_selfhosted/pages/manageUsersPage.dart';
import 'package:cashew_selfhosted/widgets/account/serverCredentialsForm.dart';
import 'package:cashew_selfhosted/widgets/accountAndBackup.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:cashew_selfhosted/widgets/settingsContainers.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

class AccountsPage extends StatefulWidget {
  const AccountsPage({Key? key, this.isPushedRoute = false}) : super(key: key);

  /// True when opened as its own pushed route rather than as page 8 of the
  /// navigation framework. A pushed route must close itself once the user is
  /// signed in -- callers like [signInAndSync] await the pop, and a page that
  /// merely swapped to its signed-in view would leave them waiting forever.
  /// That is the bug that used to strand onboarding with a dead sidebar.
  final bool isPushedRoute;

  @override
  State<AccountsPage> createState() => AccountsPageState();
}

class AccountsPageState extends State<AccountsPage> {
  void refreshState() {
    setState(() {});
  }

  Future<void> _refreshAfterManageUsers() async {
    if (selfHostedSession != null) await selfHostedFetchProfile();
    if (mounted) refreshState();
  }

  Future<void> _signOut() async {
    ledgerState.value = ConnectionStateLedger.checking;
    await selfHostedLogout();
    await disconnectLedger();
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      horizontalPaddingConstrained: true,
      dragDownToDismiss: true,
      expandedHeight: 56,
      title: getPlatform() == PlatformOS.isIOS
          ? "my-account".tr()
          : "my-account".tr(),
      appBarBackgroundColor: getPlatform() == PlatformOS.isIOS
          ? null
          : Theme.of(context).colorScheme.secondaryContainer,
      appBarBackgroundColorStart: getPlatform() == PlatformOS.isIOS
          ? null
          : Theme.of(context).colorScheme.secondaryContainer,
      bottomPadding: false,
      actions: [],
      slivers: [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: selfHostedSession == null
                ? Padding(
                    padding:
                        const EdgeInsetsDirectional.symmetric(horizontal: 18.0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        TextFont(
                          text: "login".tr(),
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 20),
                        // The same form the first-run wizard uses, so someone
                        // who skipped the wizard gets an identical experience
                        // here -- including "set up this server" if the
                        // instance still has no accounts.
                        ServerCredentialsForm(
                          mode: ServerAuthMode.signIn,
                          popOnSuccess: widget.isPushedRoute,
                          onSuccess: refreshState,
                        ),
                      ],
                    ),
                  )
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      AccountProfileSection(onSignOut: _signOut),
                      if (cachedServerProfile?.isAdmin == true)
                        SettingsContainerOpenPage(
                          openPage: const ManageUsersPage(),
                          onClosed: _refreshAfterManageUsers,
                          title: "manage-users".tr(),
                          icon: appStateSettings["outlinedIcons"]
                              ? Icons.manage_accounts_outlined
                              : Icons.manage_accounts_rounded,
                        ),
                      SizedBox(height: 75),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}
