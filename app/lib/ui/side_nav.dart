import 'package:cashew_selfhosted/ui/more/more.dart';
import 'package:cashew_selfhosted/ui/parts/controls.dart';
import 'package:cashew_selfhosted/ui/theme.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Every place of the application. A phone has the first three and "more",
/// where the others open as layers; a wide window has them all as pages.
enum UiSection {
  home('ui-home', Icons.home_rounded),
  transactions('ui-transactions', Icons.payments_rounded),
  envelopes('ui-envelopes', Icons.mail_rounded),
  more('ui-more', Icons.more_horiz_rounded),
  accounts('ui-accounts', Icons.account_balance_wallet_outlined),
  loans('ui-loans', Icons.person_rounded),
  scheduled('ui-scheduled', Icons.calendar_today_rounded),
  goals('ui-goals', Icons.flag_outlined),
  reports('ui-reports', Icons.bar_chart_rounded),
  split('ui-split-bill', Icons.call_split_rounded),
  categories('ui-categories', Icons.category_rounded),
  settings('settings', Icons.settings_rounded);

  const UiSection(this.title, this.icon);

  final String title;
  final IconData icon;

  /// The sections that stand under "more" on a phone.
  static const inside = [
    accounts,
    loans,
    scheduled,
    goals,
    reports,
    split,
    categories
  ];
}

/// The navigation of a wide window, on the black base on the left.
class UiSideNav extends StatelessWidget {
  const UiSideNav(
      {super.key,
      required this.section,
      required this.words,
      required this.onSection,
      required this.onMe});

  final UiSection section;

  /// Without them only the icons are left, with hints.
  final bool words;
  final ValueChanged<UiSection> onSection;
  final VoidCallback onMe;

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.2,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(12, safe.top + 22, 12, safe.bottom + 14),
          child: ConstrainedBox(
            constraints:
                BoxConstraints(minHeight: box.maxHeight - safe.vertical - 36),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(children: [
                  _item(UiSection.home),
                  _item(UiSection.transactions),
                  _item(UiSection.envelopes),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Divider(
                        height: 25, thickness: 1, color: Color(0xff2a2a2a)),
                  ),
                  for (final section in UiSection.inside) _item(section),
                ]),
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(children: [
                    _item(UiSection.settings),
                    const SizedBox(height: 4),
                    _me(),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(UiSection item) {
    final on = item == section, name = item.title.tr();
    final ink = on ? Colors.black : const Color(0xffc9c9c9);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: _Hover(
        color: on ? UiColors.mint : null,
        hint: words ? null : name,
        child: UiPress(
          label: name,
          selected: on,
          radius: 23,
          onTap: () => onSection(item),
          child: SizedBox(
            height: 46,
            child: Row(
              mainAxisAlignment:
                  words ? MainAxisAlignment.start : MainAxisAlignment.center,
              children: [
                if (words) const SizedBox(width: 16),
                Icon(item.icon, size: 24, color: ink),
                if (words) ...[
                  const SizedBox(width: 13),
                  Expanded(
                    child: Text(name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: UiText.style(16, bold: on, color: ink)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _me() {
    final name = personName;
    return _Hover(
      hint: words ? null : name,
      radius: 30,
      child: UiPress(
        label: name,
        radius: 30,
        onTap: onMe,
        child: SizedBox(
          height: 60,
          child: Row(
            mainAxisAlignment:
                words ? MainAxisAlignment.start : MainAxisAlignment.center,
            children: [
              if (words) const SizedBox(width: 10),
              CircleAvatar(
                radius: 21,
                backgroundColor: UiColors.peach,
                child: Text(
                    name.isEmpty ? '' : name.characters.first.toUpperCase(),
                    style: UiText.style(16, bold: true, color: Colors.black)),
              ),
              if (words) ...[
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: UiText.style(16,
                              height: 1.2, color: Colors.white)),
                      if (serverHost.isNotEmpty)
                        Text(serverHost,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: UiText.style(13,
                                height: 1.3, color: const Color(0xffa6a6a6))),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Hover extends StatefulWidget {
  const _Hover({required this.child, this.color, this.hint, this.radius = 23});

  final Widget child;
  final Color? color;
  final String? hint;
  final double radius;

  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final body = MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: widget.color ??
              (_over ? const Color(0xff1d1d1d) : const Color(0x001d1d1d)),
          borderRadius: BorderRadius.circular(widget.radius),
        ),
        child: widget.child,
      ),
    );
    return widget.hint == null
        ? body
        : Tooltip(
            message: widget.hint!, excludeFromSemantics: true, child: body);
  }
}
