import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart'
    show balanceCorrectionCategoryPk;
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/ledgerActions.dart';
import 'package:cashew_selfhosted/ui/categories/category_actions.dart';
import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/form.dart';
import 'package:cashew_selfhosted/ui/parts/menu.dart';
import 'package:cashew_selfhosted/ui/parts/notice.dart';
import 'package:cashew_selfhosted/ui/parts/rows.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/record/draft.dart' show uiCount;
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:drift/drift.dart' show Value;
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// A subcategory as the form holds it, before anything is saved.
class SubDraft {
  SubDraft({this.stored, this.archived = false})
      : key = stored?.categoryPk ?? uuid.v4(),
        name = stored?.name ?? '',
        icon = (
          asset: stored == null ? 'price-tag.png' : stored.iconName,
          emoji: stored?.emojiIconName
        );

  final TransactionCategory? stored;
  final String key;
  String name;
  UiIconChoice icon;
  bool archived;
}

/// The category's envelope with its name, colour, type and subcategories.
/// Everything is saved together.
class CategoryForm extends StatefulWidget {
  const CategoryForm({super.key, this.category, required this.income});

  final TransactionCategory? category;
  final bool income;

  @override
  State<CategoryForm> createState() => _CategoryFormState();
}

class _CategoryFormState extends State<CategoryForm> {
  late final _old = widget.category;
  late final _key = _old?.categoryPk ?? uuid.v4();

  /// Transfers and fixed balances. Only its look can be changed.
  late final _corrections = _key == balanceCorrectionCategoryPk;
  late final _name = TextEditingController(text: _old?.name ?? '')
    ..addListener(() => setState(() {}));
  late UiIconChoice _icon = (
    asset: _old == null ? 'price-tag.png' : _old!.iconName,
    emoji: _old?.emojiIconName
  );
  late Color _color = _old == null ? UiColors.category : uiColor(_old!.colour);
  late bool _income = widget.income;
  late final List<SubDraft> _subs;
  final _removed = <TransactionCategory>[];
  bool _touched = false;

  @override
  void initState() {
    super.initState();
    final ledger = Ledger.read(context);
    _subs = [
      for (final c in ledger.categories)
        if (_old != null && c.mainCategoryPk == _old!.categoryPk)
          SubDraft(
              stored: c,
              archived: ledger.archivedCategories.containsKey(c.categoryPk))
    ];
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _changed => _touched || _name.text.trim() != (_old?.name ?? '');

  /// Changes something the form will save.
  void _edit(VoidCallback change) => setState(() {
        change();
        _touched = true;
      });

  // --- Saving ----------------------------------------------------------------

  Future<void> _write() async {
    final db = database, now = DateTime.now();
    for (final gone in _removed) {
      final row = await db.getCategoryInstanceOrNull(gone.categoryPk);
      if (row != null) await db.deleteCategory(row.categoryPk);
    }
    final name = _name.text.trim();
    final colour = _old != null && uiColor(_old!.colour) == _color
        ? _old!.colour
        : uiHex(_color);
    await db.createOrUpdateCategory((_old ??
            TransactionCategory(
              categoryPk: _key,
              name: name,
              dateCreated: now,
              order: await db.getAmountOfCategories(),
              income: _income,
            ))
        .copyWith(
      name: name.isEmpty ? _old?.name : name,
      colour: Value(colour),
      iconName: Value(_icon.asset),
      emojiIconName: Value(_icon.emoji),
    ));
    for (final (i, sub) in _subs.indexed) {
      final old = sub.stored;
      if (old == null ||
          old.name != sub.name ||
          old.iconName != sub.icon.asset ||
          old.emojiIconName != sub.icon.emoji ||
          old.order != i) {
        await db.createOrUpdateCategory((old ??
                TransactionCategory(
                  categoryPk: sub.key,
                  name: sub.name,
                  dateCreated: now,
                  order: i,
                  income: _old?.income ?? _income,
                  mainCategoryPk: _key,
                ))
            .copyWith(
          name: sub.name,
          order: i,
          iconName: Value(sub.icon.asset),
          emojiIconName: Value(sub.icon.emoji),
        ));
      }
      final was = (await db.getArchivedCategories()).containsKey(sub.key);
      if (sub.archived && !was) {
        await db.archiveCategory(await db.getCategoryInstance(sub.key));
      } else if (!sub.archived && was) {
        await db.unarchiveCategory(sub.key);
      }
    }
    if (_old != null && _income != _old!.income) {
      await changeCategoryType(_key, income: _income);
    }
  }

  /// Saves the form, then [also] in the same command, and leaves.
  Future<void> _save([Future<void> Function()? also]) async {
    if (_old != null && _income != _old!.income) {
      if (!await CategoryActions(context, _old!).askType()) return;
    }
    if (!mounted) return;
    final saved = await uiCommit(
        context,
        () => database.transaction(() async {
              await _write();
              await also?.call();
            }));
    if (saved && mounted) uiClose(context);
  }

  /// A rare action of the whole category takes the unsaved changes with it.
  Future<void> _act(Future<bool> Function(CategoryActions) action) async {
    final done = await action(
        CategoryActions(context, _old!, before: _changed ? _write : null));
    if (done && mounted) {
      final route = ModalRoute.of(context);
      if (route?.isCurrent ?? false) Navigator.pop(context);
    }
  }

  // --- Pickers ---------------------------------------------------------------

  Future<void> _pickIcon() => showUiSheet<void>(
        context,
        title: 'ui-icon'.tr(),
        builder: (sheet) => IconGrid(
          value: _icon,
          color: UiTone.of(_color).color,
          onChanged: (icon) {
            _edit(() => _icon = icon);
            Navigator.pop(sheet);
          },
        ),
      );

  Future<void> _ownColor() async {
    final color = await pickCustomColor(context,
        initial: _color,
        name: _name.text.trim().isEmpty ? 'ui-category'.tr() : _name.text,
        icon: UiPicture(asset: _icon.asset, emoji: _icon.emoji, size: 40));
    if (color != null && mounted) _edit(() => _color = color);
  }

  Future<void> _openSub(SubDraft? sub) async {
    final others = [
      for (final s in _subs)
        if (s != sub && s.stored != null && !s.archived) s.stored!
    ];
    final result = await showUiSheet<Object>(
      context,
      title: (sub == null ? 'ui-new-subcategory' : 'ui-subcategory').tr(),
      builder: (_) => SubcategoryForm(
          sub: sub,
          color: UiTone.of(_color).color,
          canMerge: others.isNotEmpty),
    );
    if (result == null || !mounted) return;
    if (result is SubDraft) {
      return _edit(() {
        if (sub == null) return _subs.add(result);
        sub
          ..name = result.name
          ..icon = result.icon;
      });
    }
    sub!;
    switch (result as SubAction) {
      case SubAction.archive:
        _edit(() => sub.archived = true);
      case SubAction.delete:
        final sure = sub.stored == null ||
            await askUi(context,
                    title: 'ui-delete-one'.tr(args: [sub.name]),
                    message: 'ui-delete-sub-about'.tr(args: [_name.text]),
                    confirm: 'ui-delete'.tr()) ==
                true;
        if (sure && mounted) {
          _edit(() {
            _subs.remove(sub);
            if (sub.stored != null) _removed.add(sub.stored!);
          });
        }
      case SubAction.main:
        final sure = await askUi(context,
            title: sub.name,
            message: 'ui-make-main-category-q'.tr(),
            confirm: 'ui-make-main-category'.tr());
        if (sure == true && mounted) {
          await _save(() async => database.makeSubcategoryIntoMainCategory(
              await database.getCategoryInstance(sub.key)));
        }
      case SubAction.merge:
        await _mergeSub(sub, others);
    }
  }

  Future<void> _mergeSub(SubDraft sub, List<TransactionCategory> others) async {
    final to = await showUiSheet<TransactionCategory>(
      context,
      title: 'ui-merge-with'.tr(),
      builder: (sheet) => UiGrid(children: [
        for (final c in others)
          UiTile(
            name: c.name,
            color: _color,
            picture:
                UiPicture(asset: c.iconName, emoji: c.emojiIconName, size: 38),
            onTap: () => Navigator.pop(sheet, c),
          ),
      ]),
    );
    if (to == null || !mounted) return;
    final sure = await askUi(context,
        title: '${sub.name} → ${to.name}',
        message: 'ui-merge-sub-q'.tr(args: [to.name, sub.name]),
        confirm: 'ui-merge'.tr());
    if (sure != true || !mounted) return;
    await _save(() async => database.mergeAndDeleteSubCategory(
        await database.getCategoryInstance(sub.key), to));
  }

  // --- Drawing ---------------------------------------------------------------

  @override
  Widget build(BuildContext context) => UiDraftGuard(
        changed: _changed,
        builder: (context, back) => _old == null
            ? _form(context, back)
            : WhileExists(
                find: (ledger) => ledger.categoriesByPk[_key],
                builder: (context, _) => _form(context, back),
              ),
      );

  Widget _form(BuildContext context, VoidCallback back) {
    final ledger = Ledger.of(context);
    final actions = _old == null ? null : CategoryActions(context, _old!);
    final archived = ledger.archivedCategories.containsKey(_key);
    final live = [
      for (final s in _subs)
        if (!s.archived) s
    ];
    return UiLayer(
      onBack: back,
      rare: [
        if (actions != null && !archived && !_corrections) ...[
          if (actions.canNest && _subs.isEmpty)
            UiRare(Icons.subdirectory_arrow_right_rounded,
                label: 'ui-make-sub'.tr(), onTap: () => _act((a) => a.nest())),
          if (actions.hasOthers)
            UiRare(Icons.merge_rounded,
                label: 'ui-merge-category'.tr(),
                onTap: () => _act((a) => a.merge())),
          UiRare(Icons.archive_outlined,
              label: 'ui-to-archive'.tr(),
              onTap: () => _act((a) => a.archive())),
        ],
        if (archived)
          UiRare(Icons.unarchive_outlined,
              text: 'ui-return'.tr(),
              label: 'ui-return'.tr(),
              onTap: () => returnCategory(context, _old!)),
        if (actions != null && !_corrections)
          UiRare(Icons.delete_outline_rounded,
              label: 'ui-delete'.tr(), onTap: () => _act((a) => a.delete())),
      ],
      dock: UiAction.dock((_old == null ? 'ui-add-category' : 'ui-save').tr(),
          onTap: _name.text.trim().isEmpty ? null : _save),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _face(),
          ),
          ColorDots(
              value: _color,
              onChanged: (color) => _edit(() => _color = color),
              onCustom: _ownColor),
          const SizedBox(height: 8),
          if (_corrections)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text('ui-corrections-about'.tr(), style: UiText.small),
            )
          else ...[
            UiBox(children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  for (final (income, text) in const [
                    (false, 'ui-expense'),
                    (true, 'ui-income-one'),
                  ]) ...[
                    if (income) const SizedBox(width: 6),
                    Expanded(
                      child: UiChip(text.tr(),
                          selected: _income == income,
                          onTap: () => _edit(() => _income = income)),
                    ),
                  ],
                ]),
              ),
            ]),
            UiBox(title: 'ui-subcategories'.tr(), children: [
              UiReorder(
                onMove: (from, to) => _edit(() {
                  live.insert(to, live.removeAt(from));
                  final gone = _subs.where((s) => s.archived).toList();
                  _subs
                    ..clear()
                    ..addAll([...live, ...gone]);
                }),
                children: [
                  for (final (i, sub) in live.indexed)
                    Row(key: ValueKey(sub.key), children: [
                      Expanded(
                        child: UiRow(
                            leading: _disc(sub),
                            title: sub.name,
                            subtitle: sub.stored == null
                                ? null
                                : uiCount('ui-n-transactions',
                                    ledger.transactionsIn(sub.key)),
                            onTap: () => _openSub(sub)),
                      ),
                      UiGrip(i),
                    ]),
                ],
              ),
              NewRow('ui-add-subcategory'.tr(),
                  quiet: true, onTap: () => _openSub(null)),
              for (final sub in _subs)
                if (sub.archived)
                  UiRow(
                    leading: Opacity(opacity: .5, child: _disc(sub)),
                    title: sub.name,
                    subtitle: 'ui-in-archive'.tr(),
                    trailing: UiChip('ui-return'.tr(),
                        onTap: () => _edit(() => sub.archived = false)),
                  ),
            ]),
          ],
        ],
      ),
    );
  }

  Widget _disc(SubDraft sub) => UiIconDisc(
      asset: sub.icon.asset,
      emoji: sub.icon.emoji,
      color: UiTone.of(_color).color);

  /// The front of the envelope. The name is typed right on it.
  Widget _face() => CustomPaint(
        painter: FlapPainter(UiTone.of(_color)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 164),
          padding: const EdgeInsets.fromLTRB(6, 20, 20, 20),
          child: Row(children: [
            Expanded(
              child: TextField(
                controller: _name,
                maxLength: 40,
                minLines: 1,
                maxLines: 3,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: Colors.black,
                style:
                    UiText.style(25, bold: true, height: 1.2, tracking: -.02),
                decoration: InputDecoration(
                  hintText: 'ui-name'.tr(),
                  hintStyle: UiText.style(25,
                      bold: true,
                      height: 1.2,
                      tracking: -.02,
                      color: const Color(0x73000000)),
                  counterText: '',
                  filled: false,
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                  focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                      borderSide: const BorderSide(width: 2)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconSeal(
                picture:
                    UiPicture(asset: _icon.asset, emoji: _icon.emoji, size: 56),
                onTap: _pickIcon),
          ]),
        ),
      );
}

enum SubAction { main, merge, archive, delete }

/// The sheet of one subcategory. Closes with a [SubDraft] or a [SubAction].
class SubcategoryForm extends StatefulWidget {
  const SubcategoryForm(
      {super.key, this.sub, required this.color, required this.canMerge});

  final SubDraft? sub;
  final Color color;
  final bool canMerge;

  @override
  State<SubcategoryForm> createState() => _SubcategoryFormState();
}

class _SubcategoryFormState extends State<SubcategoryForm> {
  late final _name = TextEditingController(text: widget.sub?.name ?? '');
  late UiIconChoice _icon = widget.sub?.icon ?? SubDraft().icon;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(
        context,
        SubDraft()
          ..name = name
          ..icon = _icon);
  }

  @override
  Widget build(BuildContext context) {
    final stored = widget.sub?.stored != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          UiIconDisc(
              asset: _icon.asset,
              emoji: _icon.emoji,
              color: widget.color,
              size: 56),
          const SizedBox(width: 12),
          Expanded(
            child: UiField(
                controller: _name,
                hint: 'ui-name'.tr(),
                color: UiColors.page,
                maxLength: 40,
                maxLines: 1,
                autofocus: widget.sub == null,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _done()),
          ),
        ]),
        const SizedBox(height: 14),
        IconGrid(
            value: _icon,
            color: widget.color,
            height: 204,
            onChanged: (icon) => setState(() => _icon = icon)),
        if (widget.sub != null) ...[
          const SizedBox(height: 14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (action, text, on) in [
              (SubAction.main, 'ui-make-main-category', stored),
              (SubAction.merge, 'ui-merge', stored && widget.canMerge),
              (SubAction.archive, 'ui-to-archive', stored),
              (SubAction.delete, 'ui-delete', true),
            ])
              if (on)
                UiChip(text.tr(), onTap: () => Navigator.pop(context, action)),
          ]),
        ],
        const SizedBox(height: 14),
        UiAction('done'.tr(), onTap: _name.text.trim().isEmpty ? null : _done),
      ],
    );
  }
}
