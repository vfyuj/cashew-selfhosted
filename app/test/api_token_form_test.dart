import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/account/apiTokensSection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The read-only switch decides whether an agent may write to the budget, so
/// what it shows has to be what the form holds and sends as `canWrite`.
void main() {
  testWidgets('the read-only switch follows every tap and survives a submit',
      (tester) async {
    appStateSettings = await getDefaultPreferences();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CreateApiTokenForm(
              mcpUrl: 'http://localhost/mcp', onCreated: () async {}),
        ),
      ),
    ));

    bool shown() => tester.widget<Switch>(find.byType(Switch)).value;
    // What `_submit` negates into the request's `canWrite`.
    bool held() =>
        (tester.state(find.byType(CreateApiTokenForm)) as dynamic).readOnly;

    expect(shown(), isTrue);
    expect(held(), isTrue);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(shown(), isFalse);
    expect(held(), isFalse);

    // Nobody is signed in here, so the submit fails before any request -- but
    // it rebuilds the form, which is what used to flip the switch by itself.
    await tester.enterText(find.byType(EditableText), 'agent');
    await tester.tap(find.text('create-api-token'));
    await tester.pumpAndSettle();
    expect(shown(), isFalse);
    expect(held(), isFalse);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(shown(), isTrue);
    expect(held(), isTrue);
  });
}
