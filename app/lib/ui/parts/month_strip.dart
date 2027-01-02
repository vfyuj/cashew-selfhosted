import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// Months are counted from year 0, so neighbours differ by one.
int monthIndex(DateTime date) => date.year * 12 + date.month - 1;
DateTime monthAt(int index) => DateTime(index ~/ 12, index % 12 + 1);

/// "January", "Январь": the standalone form, with a capital letter.
String monthName(BuildContext context, DateTime month, {bool short = false}) {
  final name = DateFormat(short ? 'LLL' : 'LLLL', context.locale.toString())
      .format(month);
  return name.isEmpty ? name : name[0].toUpperCase() + name.substring(1);
}

/// The pinned strip of months. It has no position of its own: [pages] moves
/// the page and the strip together, so the names grow under the finger.
class MonthStrip extends StatefulWidget {
  const MonthStrip({
    super.key,
    required this.pages,
    required this.first,
    required this.count,
    required this.initial,
    required this.onPickMonth,
    required this.onPickYear,
  });

  final PageController pages;

  /// [monthIndex] of page 0.
  final int first, count, initial;
  final VoidCallback onPickMonth, onPickYear;

  @override
  State<MonthStrip> createState() => _MonthStripState();
}

class _MonthStripState extends State<MonthStrip> {
  double get _page => widget.pages.hasClients &&
          widget.pages.position.haveDimensions
      ? widget.pages.page!
      : (widget.initial - widget.first).toDouble();

  void _go(int page) {
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.pages.jumpToPage(page);
    } else {
      widget.pages.animateToPage(page,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic);
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          final fit = (width / 390).clamp(.8, 1.1);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            // One month is 0.3 of the width here, so a swipe can pass several.
            onHorizontalDragUpdate: (d) {
              final position = widget.pages.position;
              widget.pages.jumpTo((position.pixels -
                      d.delta.dx / .3 * widget.pages.viewportFraction)
                  .clamp(position.minScrollExtent, position.maxScrollExtent));
            },
            onHorizontalDragEnd: (d) {
              final speed = -(d.primaryVelocity ?? 0) / 1000;
              _go((_page + speed.clamp(-2, 2))
                  .round()
                  .clamp(0, widget.count - 1));
            },
            child: SizedBox(
              height: 64,
              child: AnimatedBuilder(
                animation: widget.pages,
                builder: (context, _) {
                  final page = _page;
                  return Stack(clipBehavior: Clip.hardEdge, children: [
                    for (var i = (page - 2.8).ceil();
                        i <= (page + 2.8).floor();
                        i++)
                      if (i >= 0 && i < widget.count)
                        _month(context, i, i - page, width, fit),
                  ]);
                },
              ),
            ),
          );
        },
      );

  Widget _month(
      BuildContext context, int i, double x, double width, double fit) {
    final far = x.abs(), month = monthAt(widget.first + i);
    final shift = x.sign * (far < 1 ? .3 * far : .1 + .2 * far) * width;
    final name = monthName(context, month);
    final year = (1 - far * 2).clamp(0.0, 1.0);
    return Positioned(
      key: ValueKey(i),
      left: shift - width / 2,
      width: width * 2,
      top: 0,
      child: Opacity(
        opacity: far < 1 ? 1 - .42 * far : .58 - .18 * (far - 1).clamp(0, 1),
        child: Transform.scale(
          scale: fit * (1 - .53 * far.clamp(0, 1)),
          alignment: const Alignment(0, -.4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            UiPress(
              label: '$name ${month.year}',
              selected: far < .5,
              onTap: () => far < .01 ? widget.onPickMonth() : _go(i),
              child: Text(name,
                  maxLines: 1,
                  softWrap: false,
                  style: UiText.style(30,
                      bold: true, height: 38 / 30, tracking: -.03)),
            ),
            if (year > 0)
              Opacity(
                opacity: year,
                child: UiPress(
                  label: '${month.year}',
                  onTap: widget.onPickYear,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 10, 0),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${month.year}',
                          style: UiText.style(15, height: 24 / 15)),
                      const SizedBox(width: 2),
                      const Icon(Icons.arrow_drop_down_rounded,
                          size: 18, color: UiColors.faint),
                    ]),
                  ),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

/// The grid behind a tap on the month or the year.
class PickGrid extends StatelessWidget {
  const PickGrid({
    super.key,
    required this.labels,
    required this.selected,
    required this.today,
    required this.onPick,
  });

  final List<String> labels;
  final int selected, today;
  final ValueChanged<int> onPick;

  @override
  Widget build(BuildContext context) => GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 6,
        crossAxisSpacing: 6,
        childAspectRatio: 2.05,
        children: [
          for (final (i, label) in labels.indexed)
            UiPress(
              selected: i == selected,
              onTap: () => onPick(i),
              child: Container(
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == selected ? Colors.black : UiColors.page,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Stack(alignment: Alignment.center, children: [
                  FittedBox(
                    child: Text(label,
                        style: UiText.style(16,
                            color:
                                i == selected ? Colors.white : Colors.black)),
                  ),
                  if (i == today)
                    Align(
                      alignment: const Alignment(0, .75),
                      child: CircleAvatar(
                        radius: 2.5,
                        backgroundColor:
                            i == selected ? Colors.white : Colors.black,
                      ),
                    ),
                ]),
              ),
            ),
        ],
      );
}
