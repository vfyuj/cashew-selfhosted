import 'dart:async';
import 'dart:math';

import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/database/tables.dart';
import 'package:cashew_selfhosted/functions.dart';
import 'package:cashew_selfhosted/pages/addCategoryPage.dart';
import 'package:cashew_selfhosted/struct/categoryEnvelopes.dart';
import 'package:cashew_selfhosted/struct/databaseGlobal.dart';
import 'package:cashew_selfhosted/struct/settings.dart';
import 'package:cashew_selfhosted/widgets/categoryIcon.dart';
import 'package:cashew_selfhosted/widgets/dropdownSelect.dart';
import 'package:cashew_selfhosted/widgets/fab.dart';
import 'package:cashew_selfhosted/widgets/fadeIn.dart';
import 'package:cashew_selfhosted/widgets/framework/popupFramework.dart';
import 'package:cashew_selfhosted/widgets/globalSnackbar.dart';
import 'package:cashew_selfhosted/widgets/noResults.dart';
import 'package:cashew_selfhosted/widgets/openBottomSheet.dart';
import 'package:cashew_selfhosted/widgets/openPopup.dart';
import 'package:cashew_selfhosted/widgets/openSnackbar.dart';
import 'package:cashew_selfhosted/widgets/tappable.dart';
import 'package:cashew_selfhosted/widgets/framework/pageFramework.dart';
import 'package:cashew_selfhosted/widgets/selectCategory.dart';
import 'package:cashew_selfhosted/widgets/selectChips.dart';
import 'package:cashew_selfhosted/widgets/textInput.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart' hide SliverReorderableList;
import 'package:flutter/services.dart' hide TextInput;
import 'package:cashew_selfhosted/widgets/editRowEntry.dart';
import 'package:cashew_selfhosted/modified/reorderable_list.dart';

class EditCategoriesPage extends StatefulWidget {
  EditCategoriesPage({
    Key? key,
  }) : super(key: key);

  @override
  _EditCategoriesPageState createState() => _EditCategoriesPageState();
}

class _EditCategoriesPageState extends State<EditCategoriesPage> {
  bool dragDownToDismissEnabled = true;
  int currentReorder = -1;
  String searchValue = "";
  bool showArchived = false;
  Map<String, DateTime> archived = {};
  late final List<StreamSubscription> _subscriptions = [
    database.watchArchivedCategories().listen((value) {
      if (mounted) setState(() => archived = value);
    }),
  ];

  @override
  void dispose() {
    for (final subscription in _subscriptions) subscription.cancel();
    super.dispose();
  }

  // Searching looks through the archived ones as well.
  bool isShown(TransactionCategory category) =>
      showArchived ||
      searchValue != "" ||
      !archived.containsKey(category.categoryPk);

  @override
  void initState() {
    Future.delayed(Duration.zero, () {
      database.fixOrderCategories();
    });
    super.initState();
    _subscriptions;
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: () async {
        if (searchValue != "") {
          setState(() {
            searchValue = "";
          });
          return false;
        } else {
          return true;
        }
      },
      child: PageFramework(
        horizontalPaddingConstrained: true,
        dragDownToDismiss: true,
        dragDownToDismissEnabled: dragDownToDismissEnabled,
        title: "edit-categories".tr(),
        scrollToTopButton: true,
        floatingActionButton: AnimateFABDelayed(
          fab: AddFAB(
            tooltip: "add-category".tr(),
            openPage: AddCategoryPage(
              routesToPopAfterDelete: RoutesToPopAfterDelete.None,
            ),
          ),
        ),
        actions: [
          CustomPopupMenuButton(
            showButtons: true,
            keepOutFirst: true,
            items: [
              DropdownItemMenu(
                id: "archived-categories",
                label: showArchived
                    ? "hide-archived-categories".tr()
                    : "show-archived-categories".tr(),
                icon: showArchived
                    ? appStateSettings["outlinedIcons"]
                        ? Icons.inventory_2_outlined
                        : Icons.inventory_2_rounded
                    : appStateSettings["outlinedIcons"]
                        ? Icons.archive_outlined
                        : Icons.archive_rounded,
                action: () => setState(() => showArchived = !showArchived),
              ),
              DropdownItemMenu(
                id: "add-category",
                label: "add-category".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.add_outlined
                    : Icons.add_rounded,
                action: () => pushRoute(
                  context,
                  AddCategoryPage(
                    routesToPopAfterDelete: RoutesToPopAfterDelete.None,
                  ),
                ),
              ),
              // DropdownItemMenu(
              //   id: "settings",
              //   label: "settings".tr(),
              //   icon: appStateSettings["outlinedIcons"]
              //       ? Icons.more_vert_outlined
              //       : Icons.more_vert_rounded,
              //   action: () => openBottomSheet(
              //     context,
              //     PopupFramework(hasPadding: false, child: CategorySettings()),
              //   ),
              // ),
            ],
          ),
        ],
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsetsDirectional.only(bottom: 8.0),
              child: TextInput(
                labelText: "search-categories-placeholder".tr(),
                icon: appStateSettings["outlinedIcons"]
                    ? Icons.search_outlined
                    : Icons.search_rounded,
                onSubmitted: (value) {
                  setState(() {
                    searchValue = value;
                  });
                },
                onChanged: (value) {
                  setState(() {
                    searchValue = value;
                  });
                },
                autoFocus: false,
              ),
            ),
          ),
          StreamBuilder<Map<String, List<TransactionCategory>>>(
              stream: database.watchAllSubCategoriesIndexedByMainCategoryPk(),
              builder: (context, snapshotSubCategories) {
                Map<String, List<TransactionCategory>>
                    subCategoriesIndexedByMainPk =
                    snapshotSubCategories.data ?? {};
                return StreamBuilder<List<CategoryWithDetails>>(
                  stream: database.watchAllMainCategoriesWithDetails(
                      searchFor: null),
                  // Do the search below, we search through any subcategories that may have a name
                  builder: (context, snapshot) {
                    List<CategoryWithDetails> categoriesToShow =
                        snapshot.data ?? [];

                    // Search through categories that have a subcategory name
                    categoriesToShow = categoriesToShow
                        .where(
                          (CategoryWithDetails c) => isShown(c.category),
                        )
                        .where(
                          (CategoryWithDetails c) =>
                              c.category.name
                                  .toLowerCase()
                                  .trim()
                                  .contains(searchValue.toLowerCase().trim()) ||
                              (subCategoriesIndexedByMainPk[
                                          c.category.categoryPk] ??
                                      [])
                                  .any(
                                (TransactionCategory subCategory) => subCategory
                                    .name
                                    .toLowerCase()
                                    .trim()
                                    .contains(
                                      searchValue.toLowerCase().trim(),
                                    ),
                              ),
                        )
                        .toList();

                    if (snapshot.hasData && categoriesToShow.length <= 0) {
                      return SliverToBoxAdapter(
                        child: NoResults(
                          message: "no-categories-found".tr(),
                        ),
                      );
                    }
                    if (snapshot.hasData && categoriesToShow.length > 0) {
                      return SliverReorderableList(
                        onReorderStart: (index) {
                          HapticFeedback.heavyImpact();
                          setState(() {
                            dragDownToDismissEnabled = false;
                            currentReorder = index;
                          });
                        },
                        onReorderEnd: (_) {
                          setState(() {
                            dragDownToDismissEnabled = true;
                            currentReorder = -1;
                          });
                        },
                        itemBuilder: (context, index) {
                          CategoryWithDetails categoryDetails =
                              categoriesToShow[index];
                          TransactionCategory category =
                              categoryDetails.category;
                          List<TransactionCategory> subCategories =
                              (subCategoriesIndexedByMainPk[
                                          category.categoryPk] ??
                                      [])
                                  .where(isShown)
                                  .toList();
                          final bool isArchived =
                              archived.containsKey(category.categoryPk);
                          return EditRowEntry(
                            opacity: isArchived ? 0.5 : 1,
                            canDelete: category.categoryPk !=
                                balanceCorrectionCategoryPk,
                            extraIcon: category.categoryPk == "0"
                                ? null
                                : isArchived
                                    ? appStateSettings["outlinedIcons"]
                                        ? Icons.unarchive_outlined
                                        : Icons.unarchive_rounded
                                    : appStateSettings["outlinedIcons"]
                                        ? Icons.archive_outlined
                                        : Icons.archive_rounded,
                            onExtra: () =>
                                toggleCategoryArchived(category, isArchived),
                            extraWidget: category.categoryPk ==
                                    balanceCorrectionCategoryPk
                                ? null
                                : Tooltip(
                                    message: "merge-category".tr(),
                                    child: Tappable(
                                      color: Colors.transparent,
                                      borderRadius: 18,
                                      onTap: () => mergeCategoryPopup(
                                        context,
                                        categoryOriginal: category,
                                        routesToPopAfterDelete:
                                            RoutesToPopAfterDelete.None,
                                      ),
                                      child: Container(
                                        height: double.infinity,
                                        width: 40,
                                        child: Icon(
                                            appStateSettings["outlinedIcons"]
                                                ? Icons.merge_outlined
                                                : Icons.merge_rounded),
                                      ),
                                    ),
                                  ),
                            canReorder: searchValue == "" &&
                                categoriesToShow.length != 1,
                            currentReorder:
                                currentReorder != -1 && currentReorder != index,
                            padding: EdgeInsetsDirectional.symmetric(
                                horizontal: 10, vertical: 5),
                            key: ValueKey(category.categoryPk),
                            extraWidgetsBelow: [
                              if (subCategories.length > 0)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                      bottom: 4),
                                  child: SelectChips(
                                    scrollablePositionedList: false,
                                    items: subCategories,
                                    onLongPress: (category) {
                                      pushRoute(
                                        context,
                                        AddCategoryPage(
                                          category: category,
                                          routesToPopAfterDelete:
                                              RoutesToPopAfterDelete.One,
                                        ),
                                      );
                                    },
                                    onSelected: (TransactionCategory category) {
                                      pushRoute(
                                        context,
                                        AddCategoryPage(
                                          category: category,
                                          routesToPopAfterDelete:
                                              RoutesToPopAfterDelete.One,
                                        ),
                                      );
                                    },
                                    getSelected:
                                        (TransactionCategory category) {
                                      return false;
                                    },
                                    getCustomBorderColor:
                                        (TransactionCategory category) {
                                      return dynamicPastel(
                                        context,
                                        lightenPastel(
                                          HexColor(
                                            category.colour,
                                            defaultColor: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                          ),
                                          amount: 0.3,
                                        ),
                                        amount: 0.4,
                                      );
                                    },
                                    getLabel: (TransactionCategory category) {
                                      return archived
                                              .containsKey(category.categoryPk)
                                          ? category.name +
                                              " (" +
                                              "archived".tr().toLowerCase() +
                                              ")"
                                          : category.name;
                                    },
                                    extraWidgetAfter:
                                        SelectChipsAddButtonExtraWidget(
                                      openPage: AddCategoryPage(
                                        routesToPopAfterDelete:
                                            RoutesToPopAfterDelete.One,
                                        mainCategoryPkWhenSubCategory:
                                            category.categoryPk,
                                      ),
                                    ),
                                    getAvatar: (TransactionCategory category) {
                                      return LayoutBuilder(
                                          builder: (context, constraints) {
                                        return CategoryIcon(
                                          categoryPk: "-1",
                                          category: category,
                                          emojiSize:
                                              constraints.maxWidth * 0.73,
                                          emojiScale: 1.2,
                                          size: constraints.maxWidth,
                                          sizePadding: 0,
                                          noBackground: true,
                                          canEditByLongPress: false,
                                          margin: EdgeInsetsDirectional.zero,
                                        );
                                      });
                                    },
                                  ),
                                ),
                            ],
                            content: Column(
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  mainAxisAlignment: MainAxisAlignment.start,
                                  children: [
                                    CategoryIcon(
                                      categoryPk: category.categoryPk,
                                      size: 31,
                                      category: category,
                                      canEditByLongPress: false,
                                      borderRadius: 1000,
                                      sizePadding: 23,
                                    ),
                                    Container(width: 5),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.start,
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          // The buttons leave little room on a
                                          // phone: shrink a long word rather
                                          // than break it.
                                          if (category.name
                                              .trim()
                                              .contains(" "))
                                            TextFont(
                                              text: category.name,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 19,
                                            )
                                          else
                                            FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: TextFont(
                                                text: category.name,
                                                fontWeight: FontWeight.bold,
                                                fontSize: 19,
                                              ),
                                            ),
                                          TextFont(
                                            textAlign: TextAlign.start,
                                            text: category.categoryPk == "0"
                                                ? "balance-correction".tr()
                                                : category.income
                                                    ? "income".tr()
                                                    : "expense".tr(),
                                            fontSize: 14,
                                            textColor:
                                                getColor(context, "black")
                                                    .withOpacity(0.65),
                                          ),
                                          TextFont(
                                            textAlign: TextAlign.start,
                                            text: categoryDetails
                                                    .numberTransactions
                                                    .toString() +
                                                " " +
                                                (categoryDetails
                                                            .numberTransactions ==
                                                        1
                                                    ? "transaction"
                                                        .tr()
                                                        .toLowerCase()
                                                    : "transactions"
                                                        .tr()
                                                        .toLowerCase()),
                                            fontSize: 14,
                                            textColor:
                                                getColor(context, "black")
                                                    .withOpacity(0.65),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            index: index,
                            onDelete: () async {
                              return (await deleteCategoryPopup(
                                    context,
                                    category: category,
                                    routesToPopAfterDelete:
                                        RoutesToPopAfterDelete.None,
                                  )) ==
                                  DeletePopupAction.Delete;
                            },
                            openPage: AddCategoryPage(
                              category: category,
                              routesToPopAfterDelete:
                                  RoutesToPopAfterDelete.One,
                            ),
                          );
                        },
                        itemCount: categoriesToShow.length,
                        onReorder: (_intPrevious, _intNew) async {
                          CategoryWithDetails oldCategoryDetails =
                              categoriesToShow[_intPrevious];
                          TransactionCategory oldCategory =
                              oldCategoryDetails.category;

                          // The position among every category, including the
                          // archived ones not on screen.
                          final int target =
                              _intNew > _intPrevious ? _intNew - 1 : _intNew;
                          await database.moveCategory(
                              oldCategory.categoryPk,
                              categoriesToShow[target].category.order,
                              oldCategory.order);
                          return true;
                        },
                      );
                    }
                    return SliverToBoxAdapter(
                      child: Container(),
                    );
                  },
                );
              }),
          SliverToBoxAdapter(
            child: SizedBox(height: 75),
          ),
        ],
      ),
    );
  }
}

class RefreshButton extends StatefulWidget {
  final Function onTap;
  final EdgeInsetsDirectional? padding;
  final VisualDensity? visualDensity;
  final IconData? customIcon;
  final bool? flipIcon;
  final bool? halfAnimation;
  final bool iconOnly;
  final Duration timeout;

  RefreshButton({
    required this.onTap,
    this.padding,
    this.visualDensity,
    this.customIcon,
    this.flipIcon,
    this.halfAnimation,
    this.iconOnly = false,
    this.timeout = const Duration(seconds: 5),
    Key? key,
  }) : super(key: key);

  @override
  RefreshButtonState createState() => RefreshButtonState();
}

class RefreshButtonState extends State<RefreshButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _animation;
  late Tween<double> _tween;
  bool _isEnabled = true;

  @override
  void initState() {
    _animationController = AnimationController(
      vsync: this,
      duration: Duration(seconds: 3),
    );
    _animation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOutCubicEmphasized,
    );
    _tween = Tween<double>(
        begin: 0.0, end: 12.5664 / 2 / (widget.halfAnimation == true ? 2 : 1));
    super.initState();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  void startAnimation() {
    _animationController.forward(from: 0.0);
  }

  void _onTap() async {
    if (_isEnabled) {
      startAnimation();
      setState(() {
        _isEnabled = false;
      });
      await widget.onTap();
      Timer(widget.timeout, () {
        if (mounted)
          setState(() {
            _isEnabled = true;
          });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return AnimatedOpacity(
          opacity: _isEnabled ? 1 : 0.3,
          duration: Duration(milliseconds: 500),
          child: Transform.rotate(
            angle: _tween.evaluate(_animation),
            child: Transform(
              alignment: AlignmentDirectional.center,
              transform: Matrix4.rotationY(widget.flipIcon == true ? pi : 0),
              child: widget.iconOnly == true
                  ? Icon(
                      widget.customIcon ??
                          (appStateSettings["outlinedIcons"]
                              ? Icons.refresh_outlined
                              : Icons.refresh_rounded),
                      color: Theme.of(context).colorScheme.secondary,
                    )
                  : IconButton(
                      padding: widget.padding ?? EdgeInsetsDirectional.all(15),
                      icon: Icon(widget.customIcon ??
                          (appStateSettings["outlinedIcons"]
                              ? Icons.refresh_outlined
                              : Icons.refresh_rounded)),
                      color: Theme.of(context).colorScheme.secondary,
                      onPressed: () => _onTap(),
                      visualDensity: widget.visualDensity,
                    ),
            ),
          ),
        );
      },
    );
  }
}

Future<void> toggleCategoryArchived(
    TransactionCategory category, bool isArchived) async {
  await openLoadingPopupTryCatch(() async {
    if (isArchived)
      await database.unarchiveCategory(category.categoryPk);
    else
      await database.archiveCategory(category);
    openSnackbar(
      SnackbarMessage(
        title:
            isArchived ? "unarchived-category".tr() : "archived-category".tr(),
        icon: isArchived
            ? appStateSettings["outlinedIcons"]
                ? Icons.unarchive_outlined
                : Icons.unarchive_rounded
            : appStateSettings["outlinedIcons"]
                ? Icons.archive_outlined
                : Icons.archive_rounded,
        description: category.name,
      ),
    );
  });
}

Future<DeletePopupAction?> deleteCategoryPopup(
  BuildContext context, {
  required TransactionCategory category,
  required RoutesToPopAfterDelete routesToPopAfterDelete,
}) async {
  bool isSubCategory = false;
  if (category.mainCategoryPk != null) {
    isSubCategory = true;
  }
  final bool isArchived =
      (await database.getArchivedCategories()).containsKey(category.categoryPk);
  DeletePopupAction? action = await openDeletePopup(
    context,
    title: isSubCategory
        ? "delete-subcategory-question".tr()
        : "delete-category-question".tr(),
    subtitle: category.name,
    description: isSubCategory
        ? "delete-subcategory-question-description".tr()
        : "delete-category-question-description".tr(),
    extraLabel: isArchived ? null : "archive-instead".tr(),
  );
  if (action == DeletePopupAction.Extra) {
    await toggleCategoryArchived(category, false);
  }
  if (action == DeletePopupAction.Delete) {
    int transactionsFromCategoryLength = isSubCategory
        ? (await database
                .getAllTransactionsFromSubCategory(category.categoryPk))
            .length
        : (await database.getAllTransactionsFromCategory(category.categoryPk))
            .length;
    final bool hasLoans = !isSubCategory &&
        await database.hasLoanTransactions(category.categoryPk);
    dynamic result = true;
    if (transactionsFromCategoryLength > 0) {
      result = await openPopup(
        context,
        title: isSubCategory
            ? "remove-all-transactions-from-subcategory-question".tr()
            : "delete-all-transactions-question".tr(),
        description: isSubCategory
            ? "delete-subcategory-merge-warning".tr()
            : "delete-category-merge-warning".tr() +
                (hasLoans ? " " + "delete-category-loans-warning".tr() : ""),
        icon: appStateSettings["outlinedIcons"]
            ? Icons.warning_outlined
            : Icons.warning_rounded,
        onCancel: () {
          popRoute(context, false);
        },
        onCancelLabel: "cancel".tr(),
        onSubmit: () async {
          popRoute(context, true);
        },
        onExtra2: () async {
          popRoute(context, false);
          isSubCategory
              ? mergeSubcategoryPopup(
                  context,
                  subcategoryOriginal: category,
                  routesToPopAfterDelete: routesToPopAfterDelete,
                )
              : mergeCategoryPopup(
                  context,
                  categoryOriginal: category,
                  routesToPopAfterDelete: routesToPopAfterDelete,
                );
        },
        onExtraLabel2: "move-transactions".tr(),
        onSubmitLabel: "delete".tr(),
      );
    }
    if (result == true) {
      if (routesToPopAfterDelete == RoutesToPopAfterDelete.All) {
        popAllRoutes(context);
      } else if (routesToPopAfterDelete == RoutesToPopAfterDelete.One) {
        popRoute(context);
      }
      openLoadingPopupTryCatch(() async {
        await database.deleteCategory(category.categoryPk, category.order);
        openSnackbar(
          SnackbarMessage(
            title: "deleted-category".tr(),
            icon: Icons.delete,
            description: category.name,
          ),
        );
      });
    }
  }
  return action;
}

void mergeCategoryPopup(
  BuildContext context, {
  required TransactionCategory categoryOriginal,
  required RoutesToPopAfterDelete routesToPopAfterDelete,
}) {
  openBottomSheet(
    context,
    PopupFramework(
      title: "select-category".tr(),
      subtitle: "category-to-transfer-all-transactions-to".tr(),
      child: SelectCategory(
        hideCategoryFks: [categoryOriginal.categoryPk],
        allowRearrange: false,
        popRoute: true,
        setSelectedCategory: (category) async {
          Future.delayed(Duration(milliseconds: 90), () async {
            final result = await openPopup(
              context,
              title: "merge-into".tr() + " " + category.name + "?",
              description: "merge-into-description-categories".tr(),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.merge_outlined
                  : Icons.merge_rounded,
              onSubmit: () async {
                popRoute(context, true);
              },
              onSubmitLabel: "merge".tr(),
              onCancelLabel: "cancel".tr(),
              onCancel: () {
                popRoute(context);
              },
            );
            if (result == true) {
              if (routesToPopAfterDelete == RoutesToPopAfterDelete.All) {
                popAllRoutes(context);
              } else if (routesToPopAfterDelete == RoutesToPopAfterDelete.One) {
                popRoute(context);
              }
              openLoadingPopupTryCatch(() async {
                await database.mergeAndDeleteCategory(
                    categoryOriginal, category);
                openSnackbar(
                  SnackbarMessage(
                    title: "merged-category".tr(),
                    icon: appStateSettings["outlinedIcons"]
                        ? Icons.merge_outlined
                        : Icons.merge_rounded,
                    description: categoryOriginal.name + " → " + category.name,
                  ),
                );
              });
            }
          });
        },
      ),
    ),
  );
}

void mergeSubcategoryPopup(
  BuildContext context, {
  required TransactionCategory subcategoryOriginal,
  required RoutesToPopAfterDelete routesToPopAfterDelete,
}) {
  openBottomSheet(
    context,
    PopupFramework(
      title: "select-subcategory".tr(),
      subtitle: "subcategory-to-transfer-all-transactions-to".tr(),
      child: SelectCategory(
        hideCategoryFks: [subcategoryOriginal.categoryPk],
        allowRearrange: false,
        popRoute: true,
        mainCategoryPks: [subcategoryOriginal.mainCategoryPk ?? ""],
        setSelectedCategory: (subcategory) async {
          Future.delayed(Duration(milliseconds: 90), () async {
            final result = await openPopup(
              context,
              title: "merge-into".tr() + " " + subcategory.name + "?",
              description: "merge-into-description-subcategories".tr(),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.merge_outlined
                  : Icons.merge_rounded,
              onSubmit: () async {
                popRoute(context, true);
              },
              onSubmitLabel: "merge".tr(),
              onCancelLabel: "cancel".tr(),
              onCancel: () {
                popRoute(context);
              },
            );
            if (result == true) {
              if (routesToPopAfterDelete == RoutesToPopAfterDelete.All) {
                popAllRoutes(context);
              } else if (routesToPopAfterDelete == RoutesToPopAfterDelete.One) {
                popRoute(context);
              }
              openLoadingPopupTryCatch(() async {
                await database.mergeAndDeleteSubCategory(
                    subcategoryOriginal, subcategory);
                openSnackbar(
                  SnackbarMessage(
                    title: "merged-subcategory".tr(),
                    icon: appStateSettings["outlinedIcons"]
                        ? Icons.merge_outlined
                        : Icons.merge_rounded,
                    description:
                        subcategoryOriginal.name + " → " + subcategory.name,
                  ),
                );
              });
            }
          });
        },
      ),
    ),
  );
}

void makeMainCategoryPopup(
  BuildContext context, {
  required TransactionCategory subcategoryOriginal,
  required RoutesToPopAfterDelete routesToPopAfterDelete,
}) async {
  final result = await openPopup(
    context,
    title: "make-main-category-question".tr(),
    description: "make-main-category-description".tr(),
    icon: appStateSettings["outlinedIcons"]
        ? Icons.move_down_outlined
        : Icons.move_down_rounded,
    onSubmit: () async {
      popRoute(context, true);
    },
    onSubmitLabel: "make-main-category".tr(),
    onCancelLabel: "cancel".tr(),
    onCancel: () {
      popRoute(context);
    },
  );
  if (result == true) {
    if (routesToPopAfterDelete == RoutesToPopAfterDelete.All) {
      popAllRoutes(context);
    } else if (routesToPopAfterDelete == RoutesToPopAfterDelete.One) {
      popRoute(context);
    }
    openLoadingPopupTryCatch(() async {
      await database.makeSubcategoryIntoMainCategory(subcategoryOriginal);
      openSnackbar(
        SnackbarMessage(
          title: "main-category-created".tr(),
          icon: appStateSettings["outlinedIcons"]
              ? Icons.inbox_outlined
              : Icons.inbox_rounded,
          description: subcategoryOriginal.name,
        ),
      );
    });
  }
}

void makeSubCategoryPopup(
  BuildContext context, {
  required TransactionCategory categoryOriginal,
  required RoutesToPopAfterDelete routesToPopAfterDelete,
}) {
  openBottomSheet(
    context,
    PopupFramework(
      title: "select-category".tr(),
      subtitle: "select-the-main-category-for-this-subcategory".tr(),
      child: SelectCategory(
        hideCategoryFks: [categoryOriginal.categoryPk],
        allowRearrange: false,
        popRoute: true,
        setSelectedCategory: (category) async {
          Future.delayed(Duration(milliseconds: 90), () async {
            final result = await openPopup(
              context,
              title: "make-subcategory-of".tr() + " " + category.name + "?",
              description: "make-subcategory-description-categories".tr(),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.move_up_outlined
                  : Icons.move_up_rounded,
              onSubmit: () async {
                popRoute(context, true);
              },
              onSubmitLabel: "make-subcategory".tr(),
              onCancelLabel: "cancel".tr(),
              onCancel: () {
                popRoute(context);
              },
            );
            if (result == true) {
              if (routesToPopAfterDelete == RoutesToPopAfterDelete.All) {
                popAllRoutes(context);
              } else if (routesToPopAfterDelete == RoutesToPopAfterDelete.One) {
                popRoute(context);
              }
              openLoadingPopupTryCatch(() async {
                await database.makeMainCategoryIntoSubcategory(
                    categoryOriginal, category);
                openSnackbar(
                  SnackbarMessage(
                    title: "subcategory-created".tr(),
                    icon: appStateSettings["outlinedIcons"]
                        ? Icons.move_to_inbox_outlined
                        : Icons.move_to_inbox_rounded,
                    description: categoryOriginal.name + " → " + category.name,
                  ),
                );
              });
            }
          });
        },
      ),
    ),
  );
}

class CategorySettings extends StatelessWidget {
  const CategorySettings({super.key});

  @override
  Widget build(BuildContext context) {
    //return CategoryIconPackSelection();
    return SizedBox.shrink();
  }
}
