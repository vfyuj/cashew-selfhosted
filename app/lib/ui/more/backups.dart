import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/shell.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cashew_selfhosted/struct/csvExport.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerBackup.dart';
import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/struct/selfHostedClient.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/more/people.dart' show UiExplain;
import 'package:cashew_selfhosted/ui/more/settings.dart' show RowValue;
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:cashew_selfhosted/widgets/util/saveFile.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Copies of the household's finances, on the server and as files.
class BackupsPage extends StatefulWidget {
  const BackupsPage({super.key, this.backups});

  /// Another one only in tests.
  final LedgerBackups? backups;

  @override
  State<BackupsPage> createState() => _BackupsPageState();
}

class _BackupsPageState extends State<BackupsPage> {
  late final _backups = widget.backups ?? LedgerBackups();
  List<SyncFile>? _files;
  String? _busy;

  @override
  void initState() {
    super.initState();
    _run(null, _load);
  }

  Future<void> _load() async {
    final files = [
      for (final f in await _backups.server.listFiles())
        if (!f.name.contains(RegExp(r'[/\\]')) &&
            RegExp(r'\.(sqlite|sql)$', caseSensitive: false).hasMatch(f.name))
          f
    ]..sort((a, b) => (b.modifiedTime ?? DateTime(0))
        .compareTo(a.modifiedTime ?? DateTime(0)));
    if (mounted) setState(() => _files = files);
  }

  /// One thing at a time; [what] says which in the page's only busy line.
  Future<void> _run(String? what, Future<void> Function() action) async {
    if (_busy != null) return;
    setState(() => _busy = what ?? '');
    try {
      await action();
    } on RestoreCancelled {
      // The person said so.
    } on RestoreRejected catch (error) {
      _say(error.code == 'conflict'
          ? 'ui-changed-elsewhere'
          : 'ui-restore-refused');
    } on FormatException {
      _say('ui-not-a-copy');
    } catch (error) {
      _say(error is StateError && error.message == 'ledger-conflict'
          ? 'ui-changed-elsewhere'
          : 'ui-copy-failed');
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _say(String key) {
    if (mounted) uiToast(context, key.tr());
  }

  String _often(int days) => switch (days) {
        <= 0 => 'ui-never'.tr(),
        1 => 'ui-every-daily'.tr(),
        3 => uiCount('ui-every-n-daily', 3),
        7 => 'ui-every-weekly'.tr(),
        14 => uiCount('ui-every-n-weekly', 2),
        30 => 'ui-every-monthly'.tr(),
        _ => '$days',
      };

  Future<void> _frequency() async {
    final days = await askChoice<int>(
        context,
        'ui-how-often'.tr(),
        [
          for (final d in const [1, 3, 7, 14, 30, 0]) (d, _often(d))
        ],
        _backups.autoDays,
        note: 'ui-how-often-about'.tr());
    if (days == null) return;
    await sharedPreferences.setInt(_backups.autoKey, days);
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    await _backups.create();
    await _load();
    _say('ui-copy-made');
  }

  String _when(SyncFile file) {
    final ledger = Ledger.read(context), time = file.modifiedTime?.toLocal();
    return time == null
        ? file.name
        : '${ledger.dayOf(time)}, ${DateFormat.Hm(ledger.locale).format(time)}';
  }

  Future<void> _save(String name, List<int> bytes) => saveFile(
      boxContext: context,
      dataStore: bytes,
      dataString: null,
      fileName: name,
      successMessage: 'backup-saved-success'.tr(),
      errorMessage: 'error-saving'.tr());

  void _menu(SyncFile file) => showUiMenu(context, _when(file), [
        if (_backups.canRestore)
          UiMenuItem(
              'ui-restore'.tr(),
              () => _run(
                  'ui-reading-copy',
                  () async => _restore(
                      _when(file),
                      Uint8List.fromList(
                          await _backups.server.getFile(file.name)))),
              detail: 'ui-restore-about'.tr()),
        UiMenuItem(
            'ui-download'.tr(),
            () => _run('ui-reading-copy', () async {
                  final bytes = await _backups.server.getFile(file.name);
                  _backups.guard();
                  if (mounted) await _save(file.name, bytes);
                })),
        UiMenuItem(
            'ui-delete'.tr(),
            () => _run(null, () async {
                  final sure = await askUi(context,
                      title: 'ui-delete-copy-q'.tr(),
                      message: '${_when(file)}. ${'ui-delete-for-good'.tr()}',
                      confirm: 'ui-delete'.tr());
                  if (sure != true) return;
                  _backups.guard();
                  await _backups.server.deleteFile(file.name);
                  await _load();
                  _say('ui-deleted');
                })),
      ]);

  /// Only when a file refers to an account it does not hold.
  Future<String?> _account(List<Json> wallets, int count) async {
    if (!mounted) return null;
    return askChoice<String>(
        context,
        'ui-copy-account'.tr(args: ['$count']),
        [
          for (final w in wallets)
            (
              w['wallet_pk'] as String,
              [w['name'], Ledger.symbolOf('${w['currency'] ?? ''}')].join(', ')
            )
        ],
        null);
  }

  Future<void> _restore(String name, Uint8List bytes) async {
    final preview = await _backups.preview(bytes,
        categoryLabel: 'deleted-category'.tr(), chooseWallet: _account);
    if (!mounted) return;
    if (preview.changes.isEmpty) return _say('ui-copy-same');
    final sure = await showUiSheet<bool>(context,
        title: name, builder: (_) => RestoreQuestion(preview));
    if (sure != true || !mounted) return;
    setState(() => _busy = 'ui-restoring');
    await preview.apply();
    await _load();
    _say('ui-restored');
  }

  Future<void> _fromCashew() async {
    final sure = await askUi(context,
        title: 'ui-load-cashew'.tr(),
        message: 'ui-load-cashew-about'.tr(),
        confirm: 'ui-choose-file'.tr());
    if (sure != true) return;
    final picked = await FilePicker.platform.pickFiles(withData: true);
    final file = picked?.files.single;
    if (file == null) return;
    if (file.bytes == null) throw const FormatException();
    await _restore(file.name, file.bytes!);
  }

  @override
  Widget build(BuildContext context) {
    final free = _busy == null, can = _backups.canRestore;
    final working = (_busy ?? '').isEmpty ? null : _busy!.tr();
    return UiLayer(
      title: 'ui-backups'.tr(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        UiBox(children: [
          UiRow(
              title: 'ui-how-often'.tr(),
              trailing: RowValue(_often(_backups.autoDays)),
              onTap: _frequency),
          UiRow(
              title: working ?? 'ui-copy-now'.tr(),
              enabled: free,
              onTap: () => _run('ui-copying', _create)),
        ]),
        if (_files?.isNotEmpty == true)
          UiBox(title: 'ui-on-server'.tr(), children: [
            for (final file in _files!)
              UiRow(
                leading: const UiIconDisc(
                    asset: 'safe-box.png', color: UiColors.mint),
                title: _when(file),
                subtitle: file.name.contains('-safety-')
                    ? 'ui-before-restore'.tr()
                    : null,
                onTap: free ? () => _menu(file) : null,
              ),
          ]),
        UiExplain([
          'ui-copy-explain'.tr(),
          if (!can) 'ui-copy-member'.tr(),
        ].join(' ')),
        UiBox(title: 'ui-files'.tr(), children: [
          UiRow(
              title: 'ui-download-all'.tr(),
              enabled: free,
              onTap: () => _run('ui-copying', () async {
                    final bytes = await _backups.export();
                    if (mounted) await _save(backupName('export'), bytes);
                  })),
          if (can)
            UiRow(
                title: 'ui-load-cashew'.tr(),
                enabled: free,
                onTap: () => _run('ui-reading-copy', _fromCashew)),
          // Pairing columns needs a wide screen.
          if (UiPlace.of(context) != UiPlace.phone)
            UiRow(
                title: 'ui-load-csv'.tr(),
                enabled: free,
                onTap: () => UiGo.csv(context)),
          UiRow(
              title: 'ui-download-csv'.tr(),
              enabled: free,
              onTap: () {
                final ledger = Ledger.read(context);
                _save(
                    'cashew-${DateFormat('yyyy-MM-dd', 'en').format(ledger.now)}.csv',
                    utf8.encode(transactionsCsv(ledger)));
              }),
        ]),
      ]),
    );
  }
}

/// What the household would have before and after.
class RestoreQuestion extends StatelessWidget {
  const RestoreQuestion(this.preview, {super.key});

  final RestorePreview preview;

  @override
  Widget build(BuildContext context) {
    final repairs = preview.repairs;
    final bold = UiText.style(17, bold: true);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Table(
        columnWidths: const {
          0: FlexColumnWidth(2),
          1: FlexColumnWidth(),
          2: FlexColumnWidth()
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(children: [
            const SizedBox.shrink(),
            for (final head in ['ui-now', 'ui-will-be'])
              Text(head.tr(), textAlign: TextAlign.end, style: UiText.small),
          ]),
          for (final (name, table) in const [
            ('ui-accounts', 'wallets'),
            ('ui-transactions', 'transactions'),
            ('ui-categories', 'categories'),
            ('ui-envelopes', 'category_envelopes'),
          ])
            _line(name.tr(), (preview.current['tables'][table] as List).length,
                (preview.replacement[table] as List).length, bold),
        ],
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 20),
        child: Text(
            [
              'ui-restore-warning'.tr(),
              for (final (key, count) in [
                ('backup-links', repairs.clearedLinks),
                ('backup-categories', repairs.recoveredCategories),
                ('backup-plans', repairs.orphanPlans),
                ('backup-reassigned', repairs.reassignedWallets),
              ])
                if (count > 0) key.tr(args: ['$count']),
            ].join('\n'),
            textAlign: TextAlign.center,
            style: UiText.body.copyWith(color: const Color(0xff555555))),
      ),
      // The safe answer is the large one.
      UiAction('cancel'.tr(), onTap: () => Navigator.pop(context)),
      const SizedBox(height: 4),
      UiQuietAction('ui-restore'.tr(),
          onTap: () => Navigator.pop(context, true)),
    ]);
  }

  TableRow _line(String name, int before, int after, TextStyle bold) =>
      TableRow(children: [
        Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(name, style: UiText.row)),
        Text('$before', textAlign: TextAlign.end, style: bold),
        Text('$after',
            textAlign: TextAlign.end,
            style: before == after
                ? bold
                : bold.copyWith(backgroundColor: UiColors.peach)),
      ]);
}
