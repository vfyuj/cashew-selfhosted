import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The space above the first element: the status bar plus the prototype's gap.
double uiTopInset(BuildContext context) {
  final top = MediaQuery.paddingOf(context).top;
  if (UiPlace.of(context) != UiPlace.phone) return top + 20;
  return top < 46 ? 58 : top + 12;
}

/// The black base with the light page on it and [bottom] under the page.
class UiBase extends StatelessWidget {
  const UiBase({
    super.key,
    required this.page,
    required this.bottom,
    this.leaving = kAlwaysDismissedAnimation,
  });

  final Widget page, bottom;

  /// Runs while a nested screen comes over: the page goes up, the bar fades.
  final Animation<double> leaving;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: UiColors.base,
        child: Column(children: [
          Expanded(
            child: UiLeaving(
              leaving,
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                    bottom: Radius.circular(UiShape.pageRadius)),
                child: ColoredBox(color: UiColors.page, child: page),
              ),
            ),
          ),
          FadeTransition(opacity: ReverseAnimation(leaving), child: bottom),
        ]),
      );
}

/// Moves what it holds up and away while [animation] runs.
class UiLeaving extends StatelessWidget {
  const UiLeaving(this.animation, {super.key, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final eased = CurvedAnimation(
        parent: animation,
        curve: UiMotion.curve,
        reverseCurve: UiMotion.curve.flipped);
    return FadeTransition(
      opacity: Tween(begin: 1.0, end: 0.0).animate(eased),
      child: SlideTransition(
        position:
            Tween(begin: Offset.zero, end: const Offset(0, -.7)).animate(eased),
        child: ScaleTransition(
          scale: Tween(begin: 1.0, end: .94).animate(eased),
          child: child,
        ),
      ),
    );
  }
}

/// Closes the screen that [context] is on, even from under a sheet.
void uiClose(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isActive) return;
  final navigator = Navigator.of(context);
  route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
}

/// Opens a nested screen over the black base. On a phone the page below leaves
/// upwards and a sheet comes from the bottom. In a wide window the page makes
/// room, the sheet comes from the right, and both can be used.
Route<T> uiLayerRoute<T>(WidgetBuilder builder) => _LayerRoute<T>(builder);

/// What lies on the right side of a wide window.
abstract class _SideRoute<T> extends PageRoute<T> {
  @override
  bool get opaque => false;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => UiMotion.layer;
}

class _LayerRoute<T> extends _SideRoute<T> {
  _LayerRoute(this.builder);

  final WidgetBuilder builder;

  /// A sheet over this layer dims it and does not move it.
  @override
  bool canTransitionTo(TransitionRoute<dynamic> next) => next is _LayerRoute;

  /// Beside a layer the page stays usable.
  @override
  Widget buildModalBarrier() {
    final barrier = super.buildModalBarrier();
    return Builder(
        builder: (context) => UiFrame.of(context).wide
            ? const IgnorePointer(child: SizedBox.shrink())
            : barrier);
  }

  // The widgets are the same at any width, so that resizing the window does not
  // lose what has been typed.
  @override
  Widget buildPage(BuildContext context, Animation<double> _, Animation __) {
    final media = MediaQuery.of(context);
    final frame = UiFrame(media.size.width);
    final width = frame.wide ? frame.side : frame.width;
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: width,
        child: MediaQuery(
          data: media.copyWith(size: Size(width, media.size.height)),
          child: UiPlaceScope(
            frame.wide ? UiPlace.side : UiPlace.phone,
            child: Theme(
              data: uiTheme(),
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle.light.copyWith(
                    statusBarColor: Colors.transparent,
                    systemNavigationBarColor: Colors.black),
                child: Builder(builder: builder),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The second sheet in a wide window: over the layer on the right.
class _SideSheetRoute<T> extends _SideRoute<T> {
  _SideSheetRoute(this.builder, {required this.dismissible});

  final WidgetBuilder builder;
  final bool dismissible;

  @override
  bool get barrierDismissible => dismissible;
  @override
  Duration get transitionDuration => UiMotion.sheet;

  @override
  Widget buildModalBarrier() => Builder(
      builder: (context) => ModalBarrier(
          dismissible: dismissible,
          semanticsLabel:
              MaterialLocalizations.of(context).modalBarrierDismissLabel));

  @override
  Widget buildPage(
      BuildContext context, Animation<double> animation, Animation __) {
    final media = MediaQuery.of(context), frame = UiFrame(media.size.width);
    final coming = CurvedAnimation(
        parent: MediaQuery.disableAnimationsOf(context)
            ? kAlwaysCompleteAnimation
            : animation,
        curve: UiMotion.curve,
        reverseCurve: UiMotion.curve.flipped);
    final width = frame.wide ? frame.side : frame.width;
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: width,
        child: Stack(
            alignment: Alignment.topCenter,
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: FadeTransition(
                    opacity: coming,
                    child: const ColoredBox(color: Color(0x99000000)),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(10, media.padding.top + 88, 10,
                    10 + media.viewInsets.bottom),
                child: SlideTransition(
                  position: Tween(begin: const Offset(1.1, 0), end: Offset.zero)
                      .animate(coming),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: MediaQuery(
                      data: media.copyWith(
                          size: Size(width, media.size.height),
                          viewInsets: EdgeInsets.zero,
                          padding: EdgeInsets.zero),
                      child: UiPlaceScope(
                        UiPlace.side,
                        child: Theme(
                          data: uiTheme(),
                          child: Material(
                            color: UiColors.sheet,
                            borderRadius: BorderRadius.circular(36),
                            clipBehavior: Clip.antiAlias,
                            child: Builder(builder: builder),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ]),
      ),
    );
  }
}

/// A nested screen: back and rare actions above, a light sheet, and one main
/// action or switch on the black base below it. Tapping the black area goes
/// back, like the arrow.
class UiLayer extends StatelessWidget {
  const UiLayer({
    super.key,
    this.title,
    this.name,
    required this.child,
    this.dock,
    this.rare = const [],
    this.onBack,
    this.white = false,
    this.controller,
    this.top,
    this.fills = false,
  });

  /// Takes the place of [rare]: a field next to the arrow.
  final Widget? top;

  /// The sheet is as high as it can be and [child] scrolls by itself.
  final bool fills;
  final String? title;

  /// The heading as a page of a wide window, when the layer itself has none.
  final String? name;
  final Widget child;
  final Widget? dock;
  final List<Widget> rare;
  final VoidCallback? onBack;
  final ScrollController? controller;

  /// A sheet that is one white surface; otherwise it is page-grey with boxes.
  final bool white;

  @override
  Widget build(BuildContext context) {
    final place = UiPlace.of(context), side = place == UiPlace.side;
    if (place == UiPlace.page) {
      return UiPage(
        title: title ?? name ?? '',
        actions: [...rare, if (dock != null) dock!],
        controller: controller,
        child: child,
      );
    }
    final back = onBack ?? () => Navigator.maybePop(context);
    final bottom = MediaQuery.paddingOf(context).bottom;
    final route = ModalRoute.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    final coming = CurvedAnimation(
        parent: still
            ? kAlwaysCompleteAnimation
            : route?.animation ?? kAlwaysCompleteAnimation,
        curve: UiMotion.curve,
        reverseCurve: UiMotion.curve.flipped);
    final leaving = ReverseAnimation(still
        ? kAlwaysDismissedAnimation
        : route?.secondaryAnimation ?? kAlwaysDismissedAnimation);
    Widget shown(Widget child) => FadeTransition(
        opacity: coming, child: FadeTransition(opacity: leaving, child: child));
    final sheet = _Rising(
      coming: coming,
      leaving: leaving,
      from: side ? const Offset(1.1, 0) : const Offset(0, 1.25),
      child: ClipRRect(
        borderRadius: side
            ? BorderRadius.circular(36)
            : BorderRadius.vertical(
                top: const Radius.circular(UiShape.sheetRadius),
                bottom: Radius.circular(dock == null ? 0 : UiShape.sheetRadius),
              ),
        child: ColoredBox(
          color: white ? UiColors.sheet : UiColors.page,
          child: fills
              ? SizedBox.expand(child: child)
              : SingleChildScrollView(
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
                              top: white ? 4 : 16, bottom: white ? 16 : 14),
                          child: Semantics(
                            header: true,
                            child: Text(title!,
                                textAlign: TextAlign.center,
                                style: UiText.sheetTitle),
                          ),
                        ),
                      child,
                      if (dock == null && !side) SizedBox(height: bottom),
                    ],
                  ),
                ),
        ),
      ),
    );
    final content = Padding(
      padding: EdgeInsets.fromLTRB(
          side ? 10 : 0,
          uiTopInset(context),
          side ? 10 : 0,
          (side ? 10 : 0) + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: side ? 6 : 16),
          child: shown(Row(children: [
            UiRound(Icons.arrow_back_rounded, label: "back".tr(), onTap: back),
            const SizedBox(width: 6),
            // Long words in some languages make the actions smaller, not two
            // lines high.
            if (top != null)
              Expanded(child: top!)
            else
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Row(children: [
                    for (final action in rare)
                      Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: action),
                  ]),
                ),
              ),
          ])),
        ),
        if (side) ...[
          const SizedBox(height: 12),
          Flexible(child: sheet),
        ] else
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
                    padding: const EdgeInsets.only(top: 12), child: sheet),
              ),
            ]),
          ),
        if (dock != null)
          Padding(
            padding: side
                ? const EdgeInsets.fromLTRB(6, 10, 6, 10)
                : EdgeInsets.fromLTRB(
                    16, 14, 16, bottom > 20 ? bottom + 8 : 32),
            child: shown(dock!),
          ),
      ]),
    );
    // Beside the page a short message belongs to the page, so only the full
    // screen layer is a Scaffold.
    final body = side
        ? CallbackShortcuts(
            bindings: {const SingleActivator(LogicalKeyboardKey.escape): back},
            child: Focus(
              autofocus: true,
              skipTraversal: true,
              child: Material(type: MaterialType.transparency, child: content),
            ),
          )
        : Scaffold(
            backgroundColor: Colors.transparent,
            resizeToAvoidBottomInset: false,
            body: content,
          );
    final arriving = route?.animation ?? kAlwaysCompleteAnimation;
    // Once it has arrived the layer stands on its own black base.
    return AnimatedBuilder(
      animation: arriving,
      child: body,
      builder: (context, body) => ColoredBox(
        color: arriving.isCompleted
            ? UiColors.base
            : UiColors.base.withValues(alpha: 0),
        child: body,
      ),
    );
  }
}

class _Rising extends StatelessWidget {
  const _Rising(
      {required this.coming,
      required this.leaving,
      required this.from,
      required this.child});

  final Animation<double> coming, leaving;
  final Offset from;
  final Widget child;

  @override
  Widget build(BuildContext context) => SlideTransition(
        position: Tween(begin: from, end: Offset.zero).animate(coming),
        child: FadeTransition(opacity: leaving, child: child),
      );
}

/// The second sheet: a short question or a picker over the current screen,
/// which dims behind it.
Future<T?> showUiSheet<T>(
  BuildContext context, {
  String? title,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final wide =
      MediaQuery.sizeOf(Navigator.of(context).context).width >= UiShape.wide;
  Widget content(BuildContext context) => SingleChildScrollView(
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
      );
  if (wide) {
    return Navigator.of(context)
        .push(_SideSheetRoute<T>(content, dismissible: dismissible));
  }
  return showModalBottomSheet<T>(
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
      borderRadius:
          BorderRadius.vertical(top: Radius.circular(UiShape.sheetRadius)),
    ),
    builder: (context) => ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .86),
      child: content(context),
    ),
  );
}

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

/// Something to read, with one way out.
class UiNotice extends StatelessWidget {
  const UiNotice(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 20),
            child: Text(message,
                textAlign: TextAlign.center,
                style: UiText.body.copyWith(color: const Color(0xff555555))),
          ),
          UiAction("ui-ok".tr(), onTap: () => Navigator.pop(context)),
        ],
      );
}
