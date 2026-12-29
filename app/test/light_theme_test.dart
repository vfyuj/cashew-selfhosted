import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/struct/defaultPreferences.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('light surfaces stay white with custom, gray and system accents',
      () async {
    appStateSettings = await getDefaultPreferences();
    for (final material in [true, false]) {
      for (final accent in ['0xff1b447a', '0xff777777', '0xffdb3080']) {
        appStateSettings['materialYou'] = material;
        appStateSettings['accentColor'] = accent;
        final light = getLightTheme();
        expect(light.scaffoldBackgroundColor, Colors.white);
        expect(light.canvasColor, Colors.white);
        expect(light.colorScheme.surface, Colors.white);
        expect(light.colorScheme.background, Colors.white);
        expect(getDarkTheme().scaffoldBackgroundColor, isNot(Colors.white));
      }
    }
  });
}
