import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The two sizes the prototype is photographed in, and the narrowest phone.
const phone = Size(390, 844);
const wide = Size(1280, 849);
const narrow = Size(360, 740);

/// Screenshots are written only when asked for: fonts are drawn differently on
/// the CI machines, so the ordinary test run checks numbers, not pictures.
///   REDESIGN_SHOTS=<folder> flutter test test/ui
final String? shotsFolder = Platform.environment['REDESIGN_SHOTS'];

class _Translations extends AssetLoader {
  const _Translations();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async =>
      json.decode(File('$path/${locale.languageCode}.json').readAsStringSync())
          as Map<String, dynamic>;
}

Future<void> loadUiFonts() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  EasyLocalization.logger.enableBuildModes = [];
  sharedPreferences = await SharedPreferences.getInstance();
  await EasyLocalization.ensureInitialized();
  Future<ByteData> file(String path) async =>
      ByteData.sublistView(File(path).readAsBytesSync());
  for (final (family, files) in [
    ('Avenir', ['AvenirLTStd-Roman.otf', 'AvenirLTStd-Black.otf']),
    ('Inter', ['Inter-Regular.ttf', 'Inter-Bold.ttf']),
  ]) {
    final loader = FontLoader(family);
    for (final name in files) {
      loader.addFont(file('assets/fonts/$name'));
    }
    await loader.load();
  }
  final icons = FontLoader('MaterialIcons')
    ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
  await icons.load();
}

/// Puts [child] on a screen of [size] with real fonts and translations.
Future<void> showUi(
  WidgetTester tester,
  Widget child, {
  Size size = phone,
  Locale locale = const Locale('ru'),
  double textScale = 1,
  TransitionBuilder? wrap,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    EasyLocalization(
      key: UniqueKey(),
      saveLocale: false,
      startLocale: locale,
      supportedLocales: [locale],
      path: 'assets/translations/generated',
      assetLoader: const _Translations(),
      child: Builder(
        builder: (context) => MaterialApp(
          debugShowCheckedModeBanner: false,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          locale: context.locale,
          theme: uiTheme(),
          builder: wrap,
          home: RepaintBoundary(
              key: const ValueKey('shot'), child: Material(child: child)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await loadPictures(tester);
}

/// Image.asset decodes outside the test clock, so give it real time.
Future<void> loadPictures(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element,
          onError: (_, __) {});
    }
  });
  await tester.pumpAndSettle();
}

/// Writes what is on screen to `<REDESIGN_SHOTS>/<folder>/<name>.png`. Sheets
/// live in the overlay, so the whole view is taken, not one widget.
Future<void> shoot(WidgetTester tester, String name,
    {String folder = 'phone', double pixelRatio = 1, double corner = 0}) async {
  await loadPictures(tester);
  if (shotsFolder == null) return;
  final view = tester.binding.renderViews.first;
  final layer = view.debugLayer! as OffsetLayer;
  await tester.runAsync(() async {
    var image = await layer.toImage(view.paintBounds, pixelRatio: pixelRatio);
    if (corner > 0) image = await _rounded(image, corner * pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$shotsFolder/$folder/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// Transparent corners and a thin edge, so that a light screen stands out on a
/// light web page and on a dark one.
Future<ui.Image> _rounded(ui.Image image, double radius) async {
  final recorder = ui.PictureRecorder();
  final shape = RRect.fromRectAndRadius(
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Radius.circular(radius));
  Canvas(recorder)
    ..save()
    ..clipRRect(shape)
    ..drawImage(image, Offset.zero, Paint())
    ..restore()
    ..drawRRect(
        shape.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0x59808080));
  return recorder.endRecording().toImage(image.width, image.height);
}
