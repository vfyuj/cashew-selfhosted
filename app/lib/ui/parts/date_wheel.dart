import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Every date in the app is chosen with this wheel. The time of day of
/// [initial] is kept: the redesign never shows it, but the ledger stores it.
Future<DateTime?> pickUiDate(
  BuildContext context, {
  required String title,
  required DateTime initial,
  DateTime? now,
  bool shortcuts = true,
}) =>
    showUiSheet<DateTime>(context,
        title: title,
        builder: (_) => _DateWheel(
            initial: initial,
            today: now ?? DateTime.now(),
            shortcuts: shortcuts));

class _DateWheel extends StatefulWidget {
  const _DateWheel(
      {required this.initial, required this.today, required this.shortcuts});

  final DateTime initial, today;
  final bool shortcuts;

  @override
  State<_DateWheel> createState() => _DateWheelState();
}

class _DateWheelState extends State<_DateWheel> {
  late DateTime _date = widget.initial;
  int _jump = 0;

  void _set(DateTime day) => _date = DateTime(day.year, day.month, day.day,
      widget.initial.hour, widget.initial.minute, widget.initial.second);

  @override
  Widget build(BuildContext context) {
    final yesterday = DateTime(
        widget.today.year, widget.today.month, widget.today.day - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.shortcuts)
          Row(children: [
            for (final (i, (name, day)) in [
              ("today".tr(), widget.today),
              ("yesterday".tr(), yesterday),
            ].indexed) ...[
              if (i > 0) const SizedBox(width: 6),
              Expanded(
                child: UiChip(name,
                    selected: DateUtils.isSameDay(day, _date),
                    onTap: () => setState(() {
                          _set(day);
                          _jump++;
                        })),
              ),
            ],
          ]),
        const SizedBox(height: 12),
        SizedBox(
          height: 220,
          child: CupertinoTheme(
            data: CupertinoThemeData(
              brightness: Brightness.light,
              textTheme: CupertinoTextThemeData(
                  dateTimePickerTextStyle:
                      UiText.style(21, color: Colors.black)),
            ),
            child: CupertinoDatePicker(
              key: ValueKey(_jump),
              mode: CupertinoDatePickerMode.date,
              itemExtent: 44,
              initialDateTime: _date,
              minimumYear: 1970,
              maximumYear: widget.today.year + 50,
              onDateTimeChanged: (day) => setState(() => _set(day)),
            ),
          ),
        ),
        const SizedBox(height: 14),
        UiAction("done".tr(), onTap: () => Navigator.pop(context, _date)),
      ],
    );
  }
}
