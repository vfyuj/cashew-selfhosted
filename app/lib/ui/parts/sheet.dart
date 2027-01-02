import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The space above the first element: the status bar plus the prototype's gap.
double uiTopInset(BuildContext context) {
  final top = MediaQuery.paddingOf(context).top;
  return top < 46 ? 58 : top + 12;
}

/// The black base with the light page on it and [bottom] under the page.
class UiBase extends StatelessWidget {
  const UiBase({super.key, required this.page, required this.bottom});

  final Widget page, bottom;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: UiColors.base,
        child: Column(children: [
          Expanded(
            child: ClipRRect(
              borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(UiShape.pageRadius)),
              child: ColoredBox(color: UiColors.page, child: page),
            ),
          ),
          bottom,
        ]),
      );
}

/// Opens a nested screen over the black base: the page below leaves upwards
/// and a sheet comes from the bottom. Returns what the screen is popped with.
Route<T> uiLayerRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
      opaque: false,
      transitionDuration: UiMotion.layer,
      reverseTransitionDuration: UiMotion.layer,
      pageBuilder: (context, _, __) => builder(context),
      transitionsBuilder: (context, animation, _, child) {
        if (MediaQuery.disableAnimationsOf(context)) return child;
        final eased =
            CurvedAnimation(parent: animation, curve: UiMotion.curve);
        return Stack(children: [
          Positioned.fill(
            child: FadeTransition(
              opacity: eased,
              child: const ColoredBox(color: UiColors.base),
            ),
          ),
          SlideTransition(
            position: Tween(begin: const Offset(0, 1), end: Offset.zero)
                .animate(eased),
            child: child,
          ),
        ]);
      },
    );

/// A nested screen: back and rare actions above, a light sheet, and one main
/// action or switch on the black base below it. Tapping the black area goes
/// back, like the arrow.
class UiLayer extends StatelessWidget {
  const UiLayer({
    super.key,
    this.title,
    required this.child,
    this.dock,
    this.rare = const [],
    this.onBack,
    this.white = false,
    this.controller,
  });

  final String? title;
  final Widget child;
  final Widget? dock;
  final List<Widget> rare;
  final VoidCallback? onBack;
  final ScrollController? controller;

  /// A sheet that is one white surface; otherwise it is page-grey with boxes.
  final bool white;

  @override
  Widget build(BuildContext context) {
    final back = onBack ?? () => Navigator.maybePop(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Material(
      color: UiColors.base,
      child: Padding(
        padding: EdgeInsets.only(
            top: uiTopInset(context),
            bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(children: [
              UiRound(Icons.arrow_back_rounded,
                  label: "back".tr(), onTap: back),
              const Spacer(),
              for (final action in rare)
                Padding(
                    padding: const EdgeInsets.only(left: 6), child: action),
            ]),
          ),
          Expanded(
            child: Stack(children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: back,
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ClipRRect(
                    borderRadius: BorderRadius.vertical(
                      top: const Radius.circular(UiShape.sheetRadius),
                      bottom: Radius.circular(
                          dock == null ? 0 : UiShape.sheetRadius),
                    ),
                    child: ColoredBox(
                      color: white ? UiColors.sheet : UiColors.page,
                      child: SingleChildScrollView(
                        controller: controller,
                        padding: white
                            ? const EdgeInsets.fromLTRB(16, 26, 16, 20)
                            : const EdgeInsets.fromLTRB(0, 8, 0, 6),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (title != null)
                              Padding(
                                padding: EdgeInsets.only(
                                    top: white ? 4 : 16,
                                    bottom: white ? 16 : 14),
                                child: Semantics(
                                  header: true,
                                  child: Text(title!,
                                      textAlign: TextAlign.center,
                                      style: UiText.sheetTitle),
                                ),
                              ),
                            child,
                            if (dock == null) SizedBox(height: bottom),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
          ),
          if (dock != null)
            Padding(
              padding: EdgeInsets.fromLTRB(
                  16, 14, 16, bottom > 20 ? bottom + 8 : 32),
              child: dock,
            ),
        ]),
      ),
    );
  }
}

/// The second sheet: a short question or a picker over the current screen,
/// which dims behind it.
Future<T?> showUiSheet<T>(
  BuildContext context, {
  String? title,
  required WidgetBuilder builder,
  bool dismissible = true,
}) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: dismissible,
      enableDrag: dismissible,
      backgroundColor: UiColors.sheet,
      barrierColor: const Color(0x99000000),
      constraints: const BoxConstraints(maxWidth: 480),
      sheetAnimationStyle: AnimationStyle(
        duration: UiMotion.of(context, UiMotion.sheet),
        curve: UiMotion.curve,
      ),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
            top: Radius.circular(UiShape.sheetRadius)),
      ),
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .86),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
              16,
              26,
              16,
              28 +
                  MediaQuery.viewInsetsOf(context).bottom +
                  MediaQuery.paddingOf(context).bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 16),
                  child: Semantics(
                    header: true,
                    child: Text(title,
                        textAlign: TextAlign.center, style: UiText.sheetTitle),
                  ),
                ),
              builder(context),
            ],
          ),
        ),
      ),
    );

/// A question with its consequences spelled out. True is the main answer,
/// false the alternative, null means it was dismissed.
Future<bool?> askUi(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String? alternative,
}) =>
    showUiSheet<bool>(
      context,
      title: title,
      builder: (context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
            child: Text(message,
                textAlign: TextAlign.center,
                style: UiText.body.copyWith(color: const Color(0xff555555))),
          ),
          UiAction(confirm, onTap: () => Navigator.pop(context, true)),
          const SizedBox(height: 4),
          UiQuietAction(alternative ?? "cancel".tr(),
              onTap: () => Navigator.pop(context, false)),
        ],
      ),
    );
