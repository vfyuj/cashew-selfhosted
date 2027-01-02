import 'package:cashew_selfhosted/functions.dart' show openUrl;
import 'package:cashew_selfhosted/pages/translationEditorPage.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/showChangelog.dart'
    show getChangelogString;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// What changed, as (version, title and text of each change). A change
/// without a title has an empty one.
List<(String, List<(String, String)>)> changelog(String source) {
  final versions = <(String, List<(String, String)>)>[];
  var title = '';
  for (final line in source.split('\n').map((l) => l.trim())) {
    if (line.startsWith('< ')) {
      versions.add((line.substring(2), []));
      title = '';
    } else if (line.startsWith('## ')) {
      title = line.substring(3);
    } else if (line.isNotEmpty && versions.isNotEmpty) {
      versions.last.$2.add((title, line));
      title = '';
    }
  }
  return versions;
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) => UiLayer(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: RayCard(
              tone: UiTone.of(UiColors.mint),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Cashew',
                      style: UiText.style(50,
                          bold: true, height: 1.1, tracking: -.04)),
                  Text(
                      'ui-version'.tr(args: [
                        packageInfoGlobal?.version ?? '',
                        packageInfoGlobal?.buildNumber ?? ''
                      ]),
                      style: UiText.style(15)),
                ],
              ),
            ),
          ),
          UiBox(children: [
            UiRow(
                title: 'ui-whats-new'.tr(),
                onTap: () => UiGo.layer(context, const WhatsNewPage())),
            UiRow(
                title: 'ui-source'.tr(),
                subtitle: 'ui-license'.tr(),
                onTap: () =>
                    openUrl('https://github.com/vfyuj/cashew-selfhosted')),
            UiRow(
                title: 'ui-libraries'.tr(),
                onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Cashew',
                    applicationVersion: packageInfoGlobal?.version)),
            UiRow(
                title: 'ui-grown-from'.tr(),
                subtitle: 'ui-original-author'.tr(args: ['James Kokoska']),
                onTap: () => openUrl('https://github.com/jameskokoska/Cashew')),
            UiRow(
                title: 'ui-fix-translation'.tr(),
                subtitle: 'ui-fix-translation-about'.tr(),
                onTap: () =>
                    UiGo.layer(context, const TranslationEditorPage())),
          ]),
        ]),
      );
}

class WhatsNewPage extends StatelessWidget {
  const WhatsNewPage({super.key});

  @override
  Widget build(BuildContext context) => UiLayer(
        title: 'ui-whats-new'.tr(),
        child: Column(children: [
          for (final (version, changes) in changelog(getChangelogString()))
            UiBox(title: version, children: [
              for (final (title, text) in changes)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (title.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 3),
                          child: Text(title.tr(), style: UiText.bodyBold),
                        ),
                      Text(text.tr(), style: UiText.body),
                    ],
                  ),
                ),
            ]),
        ]),
      );
}
