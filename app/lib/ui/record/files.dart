import 'dart:typed_data';

import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/struct/uploadAttachment.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/util/saveFile.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// The name the person knows, without the time the app put in front of it.
String fileLabel(String file) =>
    file.replaceFirst(RegExp(r'^\d{4}-\d\d-\d\d-\d{6}-'), '');

/// Shows [files] and lets the person add and remove them. Returns the new
/// list. [stored] are kept on the server until the form is saved; a file added
/// here and removed again is deleted at once.
Future<List<String>> editFiles(BuildContext context, List<String> files,
    {required Set<String> stored}) async {
  var list = [...files];
  await showUiSheet<void>(
    context,
    title: 'ui-attachments'.tr(),
    builder: (context) => _Files(
      files: list,
      onChanged: (next) {
        deleteUnusedFiles(list
            .toSet()
            .difference(next.toSet())
            .difference(stored));
        list = next;
      },
    ),
  );
  return list;
}

class _Files extends StatefulWidget {
  const _Files({required this.files, required this.onChanged});

  final List<String> files;
  final ValueChanged<List<String>> onChanged;

  @override
  State<_Files> createState() => _FilesState();
}

class _FilesState extends State<_Files> {
  late var _files = widget.files;
  bool _busy = false;
  String? _error;

  void _set(List<String> files) {
    setState(() => _files = files);
    widget.onChanged(files);
  }

  Future<void> _add(Future<(String, Uint8List)?> Function() pick) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final picked = await pick();
      if (picked == null) return;
      final url = await uploadAttachmentToServer(
          fileName: picked.$1, fileBytes: picked.$2);
      final file = attachmentFilenameFromUrl(url);
      if (file == null) throw StateError(url);
      if (mounted) {
        _set([..._files, file]);
      } else {
        // The sheet was closed meanwhile, so nobody would ever see it.
        await deleteUnusedFiles([file]);
      }
    } catch (_) {
      _error = 'ui-file-failed'.tr();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<(String, Uint8List)?> _photo(ImageSource source) async {
    final photo = await ImagePicker().pickImage(source: source);
    return photo == null ? null : (photo.name, await photo.readAsBytes());
  }

  Future<(String, Uint8List)?> _file() async {
    final result = await FilePicker.platform.pickFiles(withData: true);
    final file = result?.files.single;
    return file?.bytes == null ? null : (file!.name, file.bytes!);
  }

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final file in _files)
            UiRow(
              leading: const UiIconDisc(icon: Icons.attach_file_rounded),
              title: fileLabel(file),
              onTap: () => openStoredFile(context, file),
              trailing: UiChip('ui-remove'.tr(),
                  onTap: () => _set([..._files]..remove(file))),
            ),
          if (_files.isNotEmpty) const SizedBox(height: 12),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Text(_error!,
                  style: UiText.style(15, color: UiColors.red)),
            ),
          if (_busy)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Text('ui-uploading'.tr(),
                  textAlign: TextAlign.center, style: UiText.body),
            )
          else
            Wrap(spacing: 6, runSpacing: 6, children: [
              UiChip('ui-take-photo'.tr(),
                  onTap: () => _add(() => _photo(ImageSource.camera))),
              UiChip('ui-from-gallery'.tr(),
                  onTap: () => _add(() => _photo(ImageSource.gallery))),
              UiChip('ui-file'.tr(), onTap: () => _add(_file)),
            ]),
          const SizedBox(height: 16),
          UiAction('done'.tr(),
              onTap: _busy ? null : () => Navigator.pop(context)),
        ],
      );
}

/// A picture opens in a sheet; anything else goes to the device's downloads.
Future<void> openStoredFile(BuildContext context, String file) async {
  List<int>? bytes;
  try {
    bytes = await downloadAttachmentBytes(file);
  } catch (_) {}
  if (!context.mounted) return;
  if (bytes == null) return uiToast(context, 'ui-file-missing'.tr());
  final isPicture =
      RegExp(r'\.(jpe?g|png|gif|webp|bmp)$', caseSensitive: false)
          .hasMatch(file);
  if (!isPicture) {
    await saveFile(
      boxContext: context,
      dataStore: bytes,
      dataString: null,
      fileName: fileLabel(file),
      successMessage: fileLabel(file),
      errorMessage: 'ui-file-missing'.tr(),
    );
    return;
  }
  await showUiSheet<void>(
    context,
    title: fileLabel(file),
    builder: (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: InteractiveViewer(
            child: Image.memory(Uint8List.fromList(bytes!),
                errorBuilder: (_, __, ___) => Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('ui-file-missing'.tr(),
                          textAlign: TextAlign.center),
                    )),
          ),
        ),
        const SizedBox(height: 14),
        UiAction('ui-go-back'.tr(), onTap: () => Navigator.pop(context)),
      ],
    ),
  );
}
