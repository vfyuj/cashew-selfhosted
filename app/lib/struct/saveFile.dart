import 'dart:convert';
import 'dart:io';

import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:universal_html/html.dart' show AnchorElement;

/// Gives a file to the person: a download in a browser, the Downloads folder
/// on Android, the share sheet elsewhere.
Future<void> saveFile(
    BuildContext context, String name, List<int> bytes) async {
  void say(String key) {
    if (context.mounted) uiToast(context, key.tr());
  }

  try {
    if (kIsWeb) {
      (AnchorElement(
              href: 'data:application/octet-stream;base64,'
                  '${base64Encode(bytes)}')
            ..download = name)
          .click();
      return say('ui-file-saved');
    }
    if (Platform.isAndroid) {
      try {
        await File('/storage/emulated/0/Download/$name').writeAsBytes(bytes);
        return say('ui-file-saved');
      } on FileSystemException {
        // Without access to that folder the person picks a place.
      }
    } else if (!Platform.isIOS) {
      final folder = await getApplicationDocumentsDirectory();
      await File('${folder.path}/$name').writeAsBytes(bytes);
      return say('ui-file-saved');
    }
    final box =
        context.mounted ? context.findRenderObject() as RenderBox? : null;
    await Share.shareXFiles(
      [XFile.fromData(Uint8List.fromList(bytes), name: name)],
      fileNameOverrides: [name],
      sharePositionOrigin:
          box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    );
  } catch (error) {
    print('Could not save $name: $error');
    say('ui-file-not-saved');
  }
}
