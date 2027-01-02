import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/home/blocks.dart' show BigSum;
import 'package:cashew_selfhosted/ui/parts/appearance_picker.dart';
import 'package:cashew_selfhosted/ui/parts/cards.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/field.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/parts/wide.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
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
      if (changed && await askToDrop(context) != false) return;
      if (context.mounted) Navigator.pop(context);
    }

    return UiUnsaved(
      changed: () => changed,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) back();
        },
        child: builder(context, back),
      ),
    );
  }
}

/// False is the only answer that lets what was typed go.
Future<bool?> askToDrop(BuildContext context) => askUi(
      context,
      title: 'ui-drop-question'.tr(),
      message: 'ui-drop-about'.tr(),
      confirm: 'ui-go-back'.tr(),
      alternative: 'ui-dont-save'.tr(),
    );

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
  const WhileExists(
      {super.key, required this.find, required this.builder, this.onGone});

  final VoidCallback? onGone;
  final T? Function(Ledger) find;
  final Widget Function(BuildContext, T) builder;

  @override
  State<WhileExists<T>> createState() => _WhileExistsState<T>();
}

class _WhileExistsState<T extends Object> extends State<WhileExists<T>> {
  T? _last;
  bool _leaving = false;

  @override
  Widget build(BuildContext context) {
    final now = widget.find(Ledger.of(context));
    if (now != null) {
      _last = now;
    } else if (!_leaving) {
      _leaving = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // A page of a wide window gives way to its section.
        UiPlace.of(context) == UiPlace.page
            ? widget.onGone?.call()
            : uiClose(context);
      });
    }
    return _last == null
        ? const SizedBox.shrink()
        : widget.builder(context, _last!);
  }
}

/// Two choices side by side that fill the width.
class UiPair extends StatelessWidget {
  const UiPair(this.names,
      {super.key, required this.second, required this.onChanged});

  final (String, String) names;
  final bool second;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: UiChip(names.$1,
              selected: !second, onTap: () => onChanged(false)),
        ),
        const SizedBox(width: 6),
        Expanded(
          child:
              UiChip(names.$2, selected: second, onTap: () => onChanged(true)),
        ),
      ]);
}

/// The card of a form that is about one sum: the sum, a picture, a name.
class SumCard extends StatelessWidget {
  const SumCard({
    super.key,
    required this.tone,
    required this.sum,
    required this.empty,
    required this.onSum,
    required this.icon,
    required this.onIcon,
    required this.name,
    required this.hint,
  });

  final UiTone tone;
  final String sum, hint;
  final bool empty;
  final VoidCallback onSum;
  final UiIconChoice icon;
  final ValueChanged<UiIconChoice> onIcon;
  final TextEditingController name;

  Future<void> _pickIcon(BuildContext context) => showUiSheet<void>(
        context,
        title: 'ui-icon'.tr(),
        builder: (sheet) => IconGrid(
          value: icon,
          color: tone.color,
          onChanged: (icon) {
            onIcon(icon);
            Navigator.pop(sheet);
          },
        ),
      );

  @override
  Widget build(BuildContext context) => RayCard(
        tone: tone,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: UiPress(
                  label: '${'ui-amount'.tr()}: $sum',
                  onTap: onSum,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Opacity(opacity: empty ? .4 : 1, child: BigSum(sum)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              IconSeal(
                  picture:
                      UiPicture(asset: icon.asset, emoji: icon.emoji, size: 56),
                  onTap: () => _pickIcon(context)),
            ]),
            const SizedBox(height: 12),
            UiField(
                controller: name,
                hint: hint,
                maxLength: 40,
                maxLines: 1,
                color: const Color(0x80ffffff)),
          ],
        ),
      );
}
