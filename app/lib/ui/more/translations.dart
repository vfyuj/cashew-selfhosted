import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/struct/languageMap.dart';
import 'package:cashew_selfhosted/struct/saveFile.dart';
import 'package:cashew_selfhosted/struct/translationOverrides.dart';
import 'package:cashew_selfhosted/struct/translationOverridesFile.dart';
import 'package:cashew_selfhosted/ui/more/people.dart' show UiExplain;
import 'package:cashew_selfhosted/ui/more/settings.dart' show RowValue;
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// One text of the app in the language being edited.
class AppText {
  AppText(this.key, this.english, this.shipped, this.edited);

  final String key, english;

  /// Null where the language has no text of its own and shows the English one.
  final String? shipped, edited;

  String get shown => edited ?? shipped ?? english;

  late final _all = '$key $english $shown'.toLowerCase();

  bool has(String words) => _all.contains(words.trim().toLowerCase());
}

/// Names in braces that [text] has and the English text has not, or the other
/// way round. The app puts values in their place.
String? wrongPlaces(String english, String text) {
  final places = RegExp(r'\{\w*\}');
  Set<String> of(String s) => {for (final m in places.allMatches(s)) m[0]!};
  final extra = of(text).difference(of(english));
  final lost = of(english).difference(of(text));
  return extra.isNotEmpty
      ? '${extra.join(', ')} is not in the English text and will be shown '
          'as it is.'
      : lost.isNotEmpty
          ? '${lost.join(', ')} is missing. The app puts a value there.'
          : null;
}

/// Corrects the app's own texts, in the app.
///
/// Everything here is plain English, never `.tr()`: this is where a broken
/// translation gets fixed, so it cannot depend on one.
class TranslationsPage extends StatefulWidget {
  const TranslationsPage({super.key});

  @override
  State<TranslationsPage> createState() => _TranslationsPageState();
}

class _TranslationsPageState extends State<TranslationsPage> {
  final _words = TextEditingController();
  late String _language = context.locale.languageCode;
  bool _onlyEdited = false;
  List<AppText>? _texts;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_texts == null) _load();
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final language = _language;
    final english = await bundledTranslations(supportedLocales['en']!);
    final own = await bundledTranslations(supportedLocales[language]!);
    final edits = translationOverrides[language] ?? const {};
    if (!mounted || language != _language) return;
    setState(() => _texts = [
          for (final MapEntry(:key, :value) in english.entries)
            AppText(key, '$value', own[key]?.toString(), edits[key])
        ]);
  }

  Future<void> _applied() async {
    await applyTranslationOverridesNow(context);
    await _load();
  }

  Future<void> _edit(AppText text) async {
    final words = TextEditingController(text: text.shown);
    final answer = await showUiSheet<String>(
      context,
      title: text.key,
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_language != 'en')
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Text(text.english, style: UiText.body),
            ),
          UiField(
              controller: words,
              hint: 'Text',
              color: UiColors.page,
              maxLines: 8,
              action: TextInputAction.newline,
              keyboard: TextInputType.multiline,
              autofocus: true),
          ListenableBuilder(
              listenable: words,
              builder: (_, __) =>
                  UiFieldError(wrongPlaces(text.english, words.text))),
          const SizedBox(height: 12),
          UiAction('Save', onTap: () => Navigator.pop(sheet, words.text)),
          if (text.edited != null) ...[
            const SizedBox(height: 8),
            UiAction('Take back the original',
                color: UiColors.page, onTap: () => Navigator.pop(sheet, '')),
          ],
        ],
      ),
    );
    if (answer == null || !mounted) return;
    // A text like the shipped one is no edit.
    await setTranslationOverride(
        _language, text.key, answer == text.shipped ? null : answer);
    if (mounted) await _applied();
  }

  Future<void> _chooseLanguage() async {
    final chosen = await askChoice<String>(
        context,
        'Language',
        [
          for (final key in supportedLocales.keys)
            (key, languageDisplayFilter(key))
        ],
        _language);
    if (chosen == null || !mounted) return;
    setState(() {
      _language = chosen;
      _texts = null;
    });
    await _load();
  }

  Future<void> _import() async {
    // Without a filter: on some platforms the picker throws on one.
    final picked = await FilePicker.platform.pickFiles(withData: kIsWeb);
    if (picked == null || !mounted) return;
    try {
      final file = picked.files.single;
      final bytes = file.bytes ?? await File(file.path!).readAsBytes();
      final count = await importTranslationOverrides(utf8.decode(bytes));
      if (!mounted) return;
      await _applied();
      if (mounted) uiToast(context, 'Texts taken from the file: $count');
    } catch (_) {
      if (mounted) uiToast(context, 'This is not a file with translations');
    }
  }

  Future<void> _dropAll() async {
    final sure = await askUi(context,
        title: 'Take back all original texts?',
        message: 'In every language. Everything else stays as it is.',
        confirm: 'Take back');
    if (sure != true || !mounted) return;
    await clearAllTranslationOverrides();
    if (mounted) await _applied();
  }

  void _menu() => showUiMenu(context, 'Translations', [
        UiMenuItem('Save edits to a file', () {
          final day = DateTime.now().toIso8601String().split('T').first;
          saveFile(context, 'keshew-translation-overrides-$day.json',
              utf8.encode(buildTranslationOverridesExport()));
        }, enabled: translationOverrides.isNotEmpty),
        UiMenuItem('Take edits from a file', _import),
        UiMenuItem('Take back all original texts', _dropAll,
            enabled: translationOverrides.isNotEmpty),
      ]);

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final text in _texts ?? const <AppText>[])
        if ((!_onlyEdited || text.edited != null) && text.has(_words.text)) text
    ];
    return UiLayer(
      title: 'Translations',
      fills: true,
      rare: [
        UiRound(Icons.more_horiz_rounded, label: 'Actions', onTap: _menu),
      ],
      child: CustomScrollView(slivers: [
        SliverList.list(children: [
          UiBox(children: [
            UiRow(
                title: 'Language',
                trailing: RowValue(languageDisplayFilter(_language)),
                onTap: _chooseLanguage),
            UiRow(
                title: 'Only edited',
                toggled: _onlyEdited,
                onTap: () => setState(() => _onlyEdited = !_onlyEdited)),
          ]),
          if (_language == 'en')
            const UiExplain('Other languages show the English text where they '
                'have none of their own.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: UiField(
                controller: _words,
                hint: 'Text or key',
                exact: true,
                action: TextInputAction.search,
                onChanged: (_) => setState(() {})),
          ),
        ]),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
              8, 0, 8, 24 + MediaQuery.paddingOf(context).bottom),
          sliver: DecoratedSliver(
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(UiShape.boxRadius)),
            sliver: SliverList.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: UiRow(
                    key: ValueKey(shown[i].key),
                    title: shown[i].shown,
                    subtitle: shown[i].key,
                    onTap: () => _edit(shown[i])),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
