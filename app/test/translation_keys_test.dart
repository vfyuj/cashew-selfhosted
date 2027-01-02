import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart';
import 'package:cashew_selfhosted/ui/transactions/filter.dart';
import 'package:flutter_test/flutter_test.dart';

/// easy_localization does not fail on a missing key. It shows the key itself,
/// so a mistake ships as "ui-returned" on a screen nobody opened in review.
/// Every key is checked both ways: what the code asks for exists in all eight
/// languages, and nothing is kept that the code never asks for.
void main() {
  final languages = {
    for (final file in Directory('assets/translations/generated').listSync())
      file.uri.pathSegments.last.split('.').first:
          (jsonDecode(File(file.path).readAsStringSync()) as Map)
              .cast<String, String>()
  };
  final english = languages['en']!;
  final code = [
    for (final file in Directory('lib').listSync(recursive: true))
      if (file is File &&
          file.path.endsWith('.dart') &&
          !file.path.endsWith('.g.dart'))
        file.readAsStringSync()
  ].join('\n');

  /// Keys put together from a part that is known and a part that is not.
  final composed = [
    for (final match in RegExp(r"'([a-z][a-z0-9-]*-|)\$(?:\{[^}]*\}|\w+)(-[a-z-]+)?'")
        .allMatches(code))
      if ('${match[1]}${match[2] ?? ''}'.length > 3)
        RegExp('^${match[1]}[a-zA-Z0-9-]+${match[2] ?? ''}\$')
  ];

  test('the eight languages have the same keys', () {
    expect(languages.keys.toSet(),
        {'en', 'ru', 'de', 'es', 'fr', 'pt', 'uk', 'zh'});
    for (final MapEntry(key: name, value: texts) in languages.entries) {
      expect(texts.keys.toSet().difference(english.keys.toSet()), isEmpty,
          reason: name);
      expect(english.keys.toSet().difference(texts.keys.toSet()), isEmpty,
          reason: name);
      for (final key in english.keys) {
        expect(_places(texts[key]!), _places(english[key]!),
            reason: '$name: $key');
      }
    }
  });

  test('keys put together from parts exist', () {
    for (final part in composed) {
      expect(english.keys.where(part.hasMatch), isNotEmpty,
          reason: part.pattern);
    }
    for (final unit in RepeatUnit.values) {
      if (unit == RepeatUnit.custom) continue;
      for (final start in ['ui-every', 'ui-every-n', 'ui-unit']) {
        expect(english, contains('$start-${unit.name}'));
      }
    }
    for (final status in PaymentStatus.values) {
      expect(english, contains('ui-status-${status.name}'));
    }
    for (final block in HomeBlock.values) {
      expect(english, contains('${block.title}-about'));
    }
  });

  test('every key the code asks for exists', () {
    final asked = {
      for (final match in RegExp(
              r"""["']([a-z0-9][a-z0-9-]*)["']\s*\.tr\(|["']((?:ui|changelog)-[a-z0-9-]+)["']""")
          .allMatches(code.replaceAll(RegExp(r'^\s*//.*$', multiLine: true), '')))
        match[1] ?? match[2]!,
      for (final match
          in RegExp(r'^\s*(?:## )?(changelog-[a-z0-9-]+)$', multiLine: true)
              .allMatches(code))
        match[1]!
    };
    expect(asked, hasLength(greaterThan(500)));
    expect(asked.difference(english.keys.toSet()), isEmpty);
  });

  test('no key is left that the code never asks for', () {
    expect([
      for (final key in english.keys)
        if (!composed.any((c) => c.hasMatch(key)) &&
            !code.contains("'$key'") &&
            !code.contains('"$key"') &&
            !RegExp('^\\s*(## )?$key\$', multiLine: true).hasMatch(code))
          key
    ], isEmpty);
  });
}

/// How many values a text takes. Forms for different counts stand side by side,
/// and a form for one may leave the number out.
int _places(String text) => text
    .split('|')
    .map((form) => '{}'.allMatches(form).length)
    .reduce((a, b) => a > b ? a : b);
