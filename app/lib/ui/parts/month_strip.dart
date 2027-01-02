import 'dart:math';

import 'package:cashew_selfhosted/ui/ledger.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/parts/sheet.dart';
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
  double get _page =>
      widget.pages.hasClients && widget.pages.position.haveDimensions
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
  Widget build(BuildContext context) =>
      MediaQuery.withNoTextScaling(child: LayoutBuilder(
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
      ));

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

/// The month on screen, shared by every page that has a strip. Null is today's.
final shownMonth = ValueNotifier<int?>(null);

/// The first month that can be shown, and how many there are: whole years from
/// the oldest transaction, with at least two before this one and one after.
(int, int) monthSpan(Ledger ledger) {
  final now = ledger.now.year, all = ledger.transactions;
  final oldest = all.isEmpty ? now : min(now, all.last.dateCreated.year);
  final newest = all.isEmpty ? now : max(now, all.first.dateCreated.year);
  final first = min(oldest, now - 2), last = max(newest, now + 1);
  return (first * 12, (last - first + 1) * 12);
}

/// A strip of months over pages of them. The years go from the first
/// transaction to the end of the next year.
class MonthPager extends StatefulWidget {
  const MonthPager({super.key, required this.builder});

  final Widget Function(BuildContext context, DateTime month) builder;

  @override
  State<MonthPager> createState() => _MonthPagerState();
}

class _MonthPagerState extends State<MonthPager> {
  PageController? _pages;
  late int _first, _count;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final (first, count) = monthSpan(Ledger.of(context));
    if (_pages != null && first == _first && count == _count) return;
    _first = first;
    _count = count;
    final old = _pages;
    _pages = PageController(initialPage: _shown - first);
    if (old == null) {
      shownMonth.addListener(_follow);
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
    }
  }

  int get _shown => (shownMonth.value ?? monthIndex(Ledger.read(context).now))
      .clamp(_first, _first + _count - 1);

  /// Another page with a strip has moved.
  void _follow() {
    final pages = _pages!;
    if (!pages.hasClients || pages.page!.round() == _shown - _first) return;
    pages.jumpToPage(_shown - _first);
  }

  @override
  void dispose() {
    shownMonth.removeListener(_follow);
    _pages?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        SizedBox(height: uiTopInset(context) - 4),
        MonthStrip(
          key: ValueKey(_first),
          pages: _pages!,
          first: _first,
          count: _count,
          initial: _shown,
          onPickMonth: () => pickMonth(context),
          onPickYear: () =>
              pickYear(context, from: _first ~/ 12, count: _count ~/ 12),
        ),
        Expanded(
          child: PageView.builder(
            key: ValueKey(_first),
            controller: _pages,
            itemCount: _count,
            onPageChanged: (page) {
              // Passing months on the way to a far one are not chosen.
              if ((_pages!.page! - page).abs() <= .51) {
                shownMonth.value = _first + page;
              }
            },
            itemBuilder: (context, page) =>
                widget.builder(context, monthAt(_first + page)),
          ),
        ),
      ]);
}

/// The month of a wide page: two arrows, the month and the year, and what else
/// the page has at its top.
class WideMonth extends StatelessWidget {
  const WideMonth({super.key, this.actions = const [], required this.builder});

  final List<Widget> actions;
  final Widget Function(BuildContext context, DateTime month) builder;

  @override
  Widget build(BuildContext context) {
    final ledger = Ledger.of(context);
    final (first, count) = monthSpan(ledger);
    return ValueListenableBuilder(
      valueListenable: shownMonth,
      builder: (context, chosen, _) {
        final index =
            (chosen ?? monthIndex(ledger.now)).clamp(first, first + count - 1);
        final month = monthAt(index);
        Widget arrow(int by, IconData icon, String label) => UiRound(icon,
            label: label.tr(),
            onTap: index + by < first || index + by >= first + count
                ? null
                : () => shownMonth.value = index + by);
        return Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 14),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                    arrow(-1, Icons.chevron_left_rounded, 'ui-earlier'),
                    // One width for every month, so the right arrow stays in place.
                    Flexible(
                      child: SizedBox(
                        width: 300,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Semantics(
                            header: true,
                            child: Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  UiPress(
                                    onTap: () => pickMonth(context),
                                    child: Text(monthName(context, month),
                                        style: UiText.title),
                                  ),
                                  const SizedBox(width: 10),
                                  UiPress(
                                    onTap: () => pickYear(context,
                                        from: first ~/ 12, count: count ~/ 12),
                                    child: Text('${month.year}',
                                        style:
                                            UiText.style(34, tracking: -.03)),
                                  ),
                                ]),
                          ),
                        ),
                      ),
                    ),
                    arrow(1, Icons.chevron_right_rounded, 'ui-later'),
                  ])),
                  ...actions,
                ]),
          ),
          Expanded(child: builder(context, month)),
        ]);
      },
    );
  }
}

Future<void> pickMonth(BuildContext context) {
  final now = monthIndex(Ledger.read(context).now);
  final shown = monthAt(shownMonth.value ?? now);
  return showUiSheet<void>(
    context,
    title: '${shown.year}',
    builder: (sheet) => PickGrid(
      labels: [
        for (var m = 1; m <= 12; m++)
          monthName(context, DateTime(shown.year, m))
      ],
      selected: shown.month - 1,
      today: shown.year == now ~/ 12 ? now % 12 : -1,
      onPick: (i) {
        Navigator.pop(sheet);
        shownMonth.value = shown.year * 12 + i;
      },
    ),
  );
}

Future<void> pickYear(BuildContext context,
    {required int from, required int count}) {
  final now = monthIndex(Ledger.read(context).now);
  final shown = shownMonth.value ?? now;
  return showUiSheet<void>(
    context,
    title: 'ui-year'.tr(),
    builder: (sheet) => PickGrid(
      labels: [for (var i = 0; i < count; i++) '${from + i}'],
      selected: shown ~/ 12 - from,
      today: now ~/ 12 - from,
      onPick: (i) {
        Navigator.pop(sheet);
        shownMonth.value = (from + i) * 12 + shown % 12;
      },
    ),
  );
}
