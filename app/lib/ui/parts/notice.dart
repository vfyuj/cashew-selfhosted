import 'package:cashew_selfhosted/struct/liveSyncClient.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

/// A short message above the bottom bar. With [onUndo] it stays longer and
/// offers to take the action back.
void uiToast(BuildContext context, String text, {VoidCallback? onUndo}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger
    ?..clearSnackBars()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Colors.transparent,
      elevation: 0,
      padding: EdgeInsets.zero,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      duration: Duration(milliseconds: onUndo == null ? 2200 : 5000),
      content: Center(
        child: _Pill(
          text,
          action: onUndo == null ? null : 'ui-undo'.tr(),
          onAction: () {
            messenger.hideCurrentSnackBar();
            onUndo?.call();
          },
        ),
      ),
    ));
}

class _Pill extends StatelessWidget {
  const _Pill(this.text, {this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 46, maxWidth: 440),
          padding: EdgeInsets.fromLTRB(22, 4, action == null ? 22 : 6, 4),
          decoration: BoxDecoration(
            color: Colors.black,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xff444444)),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: Text(text,
                  textAlign: action == null ? TextAlign.center : null,
                  style: UiText.style(15, color: Colors.white, height: 1.3)),
            ),
            if (action != null)
              UiPress(
                onTap: onAction,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.center,
                  child: Text(action!,
                      style:
                          UiText.style(15, bold: true, color: UiColors.mint)),
                ),
              ),
          ]),
        ),
      );
}

/// Runs one command and says what happened when it did not go through. True
/// only when the server confirmed it. Forms handle [WriteFailure] themselves.
Future<bool> uiCommit(BuildContext context, Future<void> Function() command,
    {String? done, VoidCallback? onUndo}) async {
  void say(String text, [VoidCallback? undo]) {
    if (context.mounted) uiToast(context, text, onUndo: undo);
  }

  try {
    await command();
    if (done != null) say(done, onUndo);
    return true;
  } on WriteLost catch (failure) {
    say('ui-checking'.tr());
    final saved = await failure.saved;
    say(saved ? 'ui-was-saved'.tr() : 'ui-was-not-saved'.tr());
    return saved;
  } on WriteNotSent {
    say('ui-not-sent'.tr());
  } on WriteConflict {
    say('ui-changed-elsewhere'.tr());
  } on WriteRefused {
    say('ui-refused'.tr());
  }
  return false;
}

/// Saves a personal setting, or says that it could not.
Future<bool> uiSetting(
    BuildContext context, Future<bool> Function() save) async {
  final saved = await save();
  if (!saved && context.mounted) uiToast(context, 'ui-not-sent'.tr());
  return saved;
}

/// Tells about the connection over whatever is open.
class ConnectionNotice extends StatelessWidget {
  const ConnectionNotice({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ledgerState, recoveredCommand]),
        builder: (context, _) {
          final recovered = recoveredCommand.value;
          final text = ledgerKeepsScreen
              ? 'ui-no-connection'.tr()
              : recovered == null
                  ? null
                  : recovered
                      ? 'ui-last-saved'.tr()
                      : 'ui-last-not-saved'.tr();
          return SafeArea(
            minimum: const EdgeInsets.all(8),
            child: Align(
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: UiMotion.of(context, UiMotion.quick),
                child: text == null
                    ? const SizedBox.shrink()
                    : UiPress(
                        key: ValueKey(text),
                        onTap: ledgerKeepsScreen
                            ? runLiveSyncCycle
                            : () => recoveredCommand.value = null,
                        radius: 24,
                        child: _Pill(text),
                      ),
              ),
            ),
          );
        },
      );
}
