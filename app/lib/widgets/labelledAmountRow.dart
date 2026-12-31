import 'package:cashew_selfhosted/colors.dart';
import 'package:cashew_selfhosted/widgets/tappable.dart';
import 'package:cashew_selfhosted/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// A quiet label on the left, a bold figure on the right, and optionally a faint
/// " / target" after it -- the line the goal and loan card draws above its bar.
class LabelledAmountRow extends StatelessWidget {
  const LabelledAmountRow({
    required this.label,
    required this.amount,
    this.amountColor,
    this.target,
    this.fontSize = 24,
    this.onTap,
    super.key,
  });

  final String label;
  final String amount;

  /// Null means the ordinary text colour.
  final Color? amountColor;
  final String? target;
  final double fontSize;

  /// Tapping the figures, when that does something other than tapping the card.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color black = getColor(context, "black");
    // Two long figures beside a long word do not always fit on a phone;
    // shrinking keeps every digit.
    final Widget figures = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TextFont(
            text: amount,
            fontSize: fontSize,
            fontWeight: FontWeight.bold,
            textColor: amountColor ?? black,
          ),
          if (target != null)
            Padding(
              padding:
                  EdgeInsetsDirectional.only(bottom: fontSize > 15 ? 2 : 0),
              child: TextFont(
                text: " / " + target!,
                fontSize: 15,
                textColor: black.withOpacity(0.3),
              ),
            ),
        ],
      ),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 150),
          child: Padding(
            padding: EdgeInsetsDirectional.only(bottom: fontSize > 15 ? 2 : 0),
            child: TextFont(
              text: label,
              fontSize: 15,
              textColor: black.withOpacity(0.65),
              maxLines: 1,
            ),
          ),
        ),
        SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: onTap == null
                ? figures
                : Tappable(
                    color: Colors.transparent,
                    borderRadius: 10,
                    onTap: onTap,
                    child: figures,
                  ),
          ),
        ),
      ],
    );
  }
}
