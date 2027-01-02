import 'dart:convert';

import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/struct/translationOverrides.dart';

// Edits of the translations stay on the device that made them. This file is
// how they travel: to another device, or into the repository with
// `tool/merge_translation_overrides.dart`, which makes them everyone's.

/// Identifies the file to the repository tool, which refuses anything else.
const translationOverridesFormat = 'cashew-selfhosted-translation-overrides';
const translationOverridesFormatVersion = 1;

String buildTranslationOverridesExport() =>
    const JsonEncoder.withIndent('  ').convert({
      'format': translationOverridesFormat,
      'version': translationOverridesFormatVersion,
      'appVersion': packageInfoGlobal?.version ?? '',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'overrides': translationOverrides,
    });

/// Adds the edits of a file to those already made, and says how many there
/// were. Edits that the file does not mention stay. Throws a [FormatException]
/// if the file is something else, before anything has changed.
Future<int> importTranslationOverrides(String contents) async {
  final file = jsonDecode(contents);
  if (file is! Map || file['format'] != translationOverridesFormat) {
    throw const FormatException('Not a file with translations');
  }
  final edits = <(String, String, String)>[
    for (final MapEntry(key: language, value: texts)
        in (file['overrides'] as Map? ?? {}).entries)
      if (texts is Map)
        for (final MapEntry(:key, :value) in texts.entries)
          if ('$value'.trim().isNotEmpty) ('$language', '$key', '$value'),
  ];
  for (final (language, key, value) in edits) {
    (translationOverrides[language] ??= {})[key] = value;
  }
  await persistTranslationOverrides();
  return edits.length;
}
