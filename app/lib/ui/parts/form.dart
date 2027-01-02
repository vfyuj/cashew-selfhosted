import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Asks before what was typed is lost. [builder] gets the way back.
class UiDraftGuard extends StatelessWidget {
  const UiDraftGuard({super.key, required this.changed, required this.builder});

  final bool changed;
  final Widget Function(BuildContext, VoidCallback back) builder;

  @override
  Widget build(BuildContext context) {
    Future<void> back() async {
      if (changed) {
        final stay = await askUi(
          context,
          title: 'ui-drop-question'.tr(),
          message: 'ui-drop-about'.tr(),
          confirm: 'ui-go-back'.tr(),
          alternative: 'ui-dont-save'.tr(),
        );
        if (stay != false || !context.mounted) return;
      }
      Navigator.pop(context);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: builder(context, back),
    );
  }
}

/// The white circle with a picture that can be changed.
class IconSeal extends StatelessWidget {
  const IconSeal({super.key, required this.picture, required this.onTap});

  final Widget picture;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => UiPress(
        label: 'ui-icon'.tr(),
        radius: 48,
        onTap: onTap,
        child: SizedBox.square(
          dimension: 96,
          child: Stack(clipBehavior: Clip.none, children: [
            Container(
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: Colors.white, shape: BoxShape.circle),
              child: picture,
            ),
            const Positioned(
              right: -4,
              bottom: -4,
              child: CircleAvatar(
                radius: 17,
                backgroundColor: Colors.black,
                child: Icon(Icons.edit_rounded, size: 17, color: Colors.white),
              ),
            ),
          ]),
        ),
      );
}

/// Builds from what [find] gives. Once that is gone, deleted here or by somebody
/// else, the screen closes by itself.
class WhileExists<T extends Object> extends StatefulWidget {
  const WhileExists({super.key, required this.find, required this.builder});

  final T? Function(Ledger) find;
  final Widget Function(BuildContext, T) builder;

  @override
  State<WhileExists<T>> createState() => _WhileExistsState<T>();
}

class _WhileExistsState<T extends Object> extends State<WhileExists<T>> {
  T? _last;
  bool _leaving = false;

  void _leave() {
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    final navigator = Navigator.of(context);
    route.isCurrent ? navigator.pop() : navigator.removeRoute(route);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.find(Ledger.of(context));
    if (now != null) {
      _last = now;
    } else if (!_leaving) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _leave();
      });
    }
    return _last == null
        ? const SizedBox.shrink()
        : widget.builder(context, _last!);
  }
}
