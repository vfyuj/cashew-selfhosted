import 'package:cashew_selfhosted/pages/accountsPage.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/settingsContainers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('manage users entry is shown only to administrators',
      (tester) async {
    appStateSettings = await getDefaultPreferences();
    selfHostedSession = SelfHostedSession(
      serverUrl: 'http://example.test',
      email: 'person@example.test',
      sessionToken: 'test-token',
      expiresAt: DateTime.now().add(const Duration(days: 1)),
    );

    cachedServerProfile = ServerProfile(
      id: 1,
      email: 'person@example.test',
      name: 'Person',
      isAdmin: true,
    );
    await tester.pumpWidget(const MaterialApp(home: AccountsPage()));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsContainerOpenPage), findsOneWidget);

    cachedServerProfile = ServerProfile(
      id: 1,
      email: 'person@example.test',
      name: 'Person',
      isAdmin: false,
    );
    await tester.pumpWidget(const MaterialApp(home: AccountsPage()));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsContainerOpenPage), findsNothing);

    selfHostedSession = null;
    cachedServerProfile = null;
    appStateSettings = {};
  });
}
