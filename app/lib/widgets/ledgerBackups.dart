import 'dart:typed_data';

import 'package:easy_localization/easy_localization.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../struct/databaseGlobal.dart';
import '../struct/ledgerBackup.dart';
import '../struct/liveSyncClient.dart' show Json, RestoreRejected;
import '../struct/selfHostedClient.dart' show SyncFile;
import 'globalSnackbar.dart';
import 'openSnackbar.dart';
import 'outlinedButtonStacked.dart';
import 'settingsContainers.dart';
import 'util/saveFile.dart';

class LedgerBackupSection extends StatefulWidget {
  const LedgerBackupSection({super.key});
  @override
  State<LedgerBackupSection> createState() => _LedgerBackupSectionState();
}

class _LedgerBackupSectionState extends State<LedgerBackupSection> {
  late final backups = LedgerBackups();
  bool busy = false;

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on RestoreCancelled {
      return;
    } on RestoreRejected catch (error) {
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
                title: Text('error-importing'.tr()),
                content: Text(error.code == 'conflict'
                    ? 'ledger-conflict'.tr()
                    : '${"backup-rejected".tr()}\n\n${error.code}'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: Text('close'.tr()))
                ],
              ));
    } catch (error) {
      if (mounted)
        openSnackbar(SnackbarMessage(
            title: error is FormatException
                ? 'backup-invalid-file'.tr()
                : error is StateError && error.message == 'ledger-conflict'
                    ? 'ledger-conflict'.tr()
                    : 'backup-operation-failed'.tr(),
            icon: Icons.warning_amber_rounded));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download(String name, List<int> bytes) async {
    if (!mounted) return;
    backups.guard();
    await saveFile(
        boxContext: context,
        dataStore: bytes,
        dataString: null,
        fileName: name,
        successMessage: 'backup-saved-success'.tr(),
        errorMessage: 'error-saving'.tr());
  }

  Future<bool> confirm(String title, String details, String submit) async {
    if (!mounted) return false;
    return await showDialog<bool>(
            context: context,
            builder: (dialog) => AlertDialog(
                    title: Text(title),
                    scrollable: true,
                    content: Text(details),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(dialog, false),
                          child: Text('cancel'.tr())),
                      FilledButton(
                          onPressed: () => Navigator.pop(dialog, true),
                          child: Text(submit)),
                    ])) ??
        false;
  }

  Future<String?> chooseWallet(List<Json> wallets, int count) async {
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text('select-account'.tr()),
        children: [
          Padding(
              padding: const EdgeInsets.all(20),
              child: Text('backup-missing-wallet'.tr(args: ['$count']))),
          for (final wallet in wallets)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, wallet['wallet_pk']),
              child: Text('${wallet['name']}  ${wallet['currency'] ?? ''}'),
            ),
          SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog),
              child: Text('cancel'.tr()))
        ],
      ),
    );
  }

  Future<void> restore(String name, Uint8List bytes) async {
    if (!mounted) return;
    final preview = await backups.preview(bytes,
        categoryLabel: 'deleted-category'.tr(), chooseWallet: chooseWallet);
    if (!mounted) return;
    if (preview.changes.isEmpty) {
      openSnackbar(SnackbarMessage(title: 'backup-identical'.tr()));
      return;
    }
    String counts(String table) =>
        '${preview.current['tables'][table].length} → ${preview.replacement[table].length}';
    final repairs = preview.repairs;
    final details = [
      name,
      '${"accounts".tr()}  ${counts("wallets")}',
      '${"transactions".tr()}  ${counts("transactions")}',
      '${"categories".tr()}  ${counts("categories")}',
      '${"envelopes".tr()}  ${counts("category_envelopes")}',
      if (repairs.clearedLinks > 0)
        'backup-links'.tr(args: ['${repairs.clearedLinks}']),
      if (repairs.recoveredCategories > 0)
        'backup-categories'.tr(args: ['${repairs.recoveredCategories}']),
      if (repairs.orphanLimits > 0)
        'backup-limits'.tr(args: ['${repairs.orphanLimits}']),
      if (repairs.orphanPlans > 0)
        'backup-plans'.tr(args: ['${repairs.orphanPlans}']),
      if (repairs.reassignedWallets > 0)
        'backup-reassigned'.tr(args: ['${repairs.reassignedWallets}']),
      '',
      'backup-restore-warning'.tr(),
    ].join('\n');
    if (!await confirm('load-backup'.tr(), details, 'restore'.tr())) return;
    await preview.apply();
  }

  Future<void> pickFile() async {
    final files = await FilePicker.platform.pickFiles(withData: true);
    if (files == null) return;
    final file = files.files.single;
    if (file.bytes == null) throw const FormatException();
    await restore(file.name, file.bytes!);
  }

  Future<void> manage({bool restoring = false}) async {
    backups.guard();
    final store = backups.server;
    final files = (await store.listFiles())
        .where((f) =>
            !f.name.contains(RegExp(r'[/\\]')) &&
            RegExp(r'\.(sqlite|sql)$', caseSensitive: false).hasMatch(f.name))
        .toList();
    if (!mounted) return;
    backups.guard();
    final selected = await showDialog<(String, SyncFile)>(
        context: context,
        builder: (dialog) => AlertDialog(
                title: Text(
                    (restoring ? 'restore-a-backup' : 'backup-manage').tr()),
                content: SizedBox(
                    width: 480,
                    height: files.isEmpty
                        ? null
                        : MediaQuery.sizeOf(dialog).height * .45,
                    child: files.isEmpty
                        ? Text('backup-empty'.tr())
                        : ListView.builder(
                            itemCount: files.length,
                            itemBuilder: (_, index) {
                              final file = files[index];
                              final date = file.modifiedTime?.toLocal();
                              return ListTile(
                                  onTap: restoring
                                      ? () => Navigator.pop(
                                          dialog, ('restore', file))
                                      : null,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(file.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: date == null
                                      ? null
                                      : Text(DateFormat('yyyy-MM-dd HH:mm')
                                          .format(date)),
                                  trailing: restoring
                                      ? const Icon(
                                          Icons.cloud_download_outlined)
                                      : PopupMenuButton<String>(
                                          onSelected: (value) => Navigator.pop(
                                              dialog, (value, file)),
                                          itemBuilder: (_) => [
                                                PopupMenuItem(
                                                    value: 'download',
                                                    child: Text(
                                                        'backup-download'
                                                            .tr())),
                                                PopupMenuItem(
                                                    value: 'delete',
                                                    child: Text('delete'.tr())),
                                              ]));
                            })),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialog),
                      child: Text('close'.tr()))
                ]));
    if (selected == null || !mounted) return;
    backups.guard();
    final (action, file) = selected;
    if (action == 'delete') {
      if (!await confirm('delete-backup'.tr(), file.name, 'delete'.tr()))
        return;
      backups.guard();
      await store.deleteFile(file.name);
      openSnackbar(SnackbarMessage(title: 'deleted-backup'.tr()));
    } else {
      final bytes = await store.getFile(file.name);
      if (action == 'restore') {
        await restore(file.name, Uint8List.fromList(bytes));
      } else {
        await download(file.name, bytes);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AbsorbPointer(
        absorbing: busy,
        child: Column(children: [
          if (busy) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            child: Row(children: [
              Expanded(
                  child: OutlinedButtonStacked(
                      text: 'backup'.tr(),
                      iconData: Icons.cloud_upload_outlined,
                      onTap: () => run(() async {
                            final name = await backups.create();
                            openSnackbar(SnackbarMessage(
                                title: 'backup-created'.tr(),
                                description: name));
                          }))),
              if (backups.canRestore) ...[
                const SizedBox(width: 15),
                Expanded(
                    child: OutlinedButtonStacked(
                        text: 'restore'.tr(),
                        iconData: Icons.cloud_download_outlined,
                        onTap: () => run(() => manage(restoring: true)))),
              ],
            ]),
          ),
          SettingsContainer(
              title: 'backup-manage'.tr(),
              description: 'backup-scope'.tr(),
              icon: Icons.folder_open_outlined,
              onTap: () => run(manage)),
          SettingsContainerSwitch(
              title: 'auto-backups'.tr(),
              description: 'auto-backups-description'.tr(),
              icon: Icons.schedule,
              initialValue: backups.autoDays > 0,
              onSwitched: (enabled) => run(() async {
                    await sharedPreferences.setInt(backups.autoKey,
                        enabled ? LedgerBackups.defaultFrequencyDays : 0);
                  })),
          if (backups.autoDays > 0)
            SettingsContainerDropdown(
                title: 'backup-frequency'.tr(),
                initial: backups.autoDays.toString(),
                items: const ['1', '3', '7', '14', '30'],
                getLabel: (value) => '$value ${"days".tr()}',
                onChanged: (value) => run(() async {
                      await sharedPreferences.setInt(
                          backups.autoKey, int.parse(value));
                    })),
          SettingsHeader(title: 'SQL'),
          SettingsContainer(
              title: 'export-data-file'.tr() + ' (.sql)',
              icon: Icons.file_download_outlined,
              onTap: () => run(() async => download(
                  backupName('export', extension: 'sql'),
                  await backups.export()))),
          if (backups.canRestore)
            SettingsContainer(
                title: 'import-data-file'.tr() + ' (.sql, .sqlite)',
                icon: Icons.file_upload_outlined,
                onTap: () => run(pickFile)),
        ]));
  }
}
