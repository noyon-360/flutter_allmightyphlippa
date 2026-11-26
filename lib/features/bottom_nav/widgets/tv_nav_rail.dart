import 'package:flutter/material.dart';

import '../../../core/common/widgets/tv_focus_wrapper.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/assest_const.dart';
import '../../../core/utils/app_svg.dart';
import 'floating_nav_bar.dart';
import 'package:flutter_almightyflippa/core/config/app_palette.dart';

/// Android TV's main navigation: a vertical rail down the left edge, the
/// layout TV apps are expected to use (the phone's [FloatingNavBar] at the
/// bottom reads as a stretched phone UI on a television).
///
/// Left from the page content reaches the rail; Right goes back into it.
/// While the content has focus the rail shrinks to its icons ([expanded]
/// false) so the page gets the screen (client feedback, Android TV V1).
class TvNavRail extends StatelessWidget {
  final List<FloatingNavItem> items;
  final int selectedIndex;
  final bool expanded;
  final ValueChanged<int> onSelected;

  const TvNavRail({
    super.key,
    required this.items,
    required this.selectedIndex,
    this.expanded = true,
    required this.onSelected,
  });

  static const double width = 184;
  static const double collapsedWidth = 72;

  @override
  Widget build(BuildContext context) {
    // The rail's background runs to the screen edges; its content stays
    // inside the overscan-safe area (TvLayout's padding).
    final safe = MediaQuery.of(context).padding;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      width: (expanded ? width : collapsedWidth) + safe.left,
      decoration: BoxDecoration(
        color: context.isDarkTheme
            ? const Color(0xFF0E0E0E)
            : context.palette.surface,
        border: Border(
          right: BorderSide(
            color: context.palette.textPrimary.withValues(alpha: 0.08),
          ),
        ),
      ),
      padding: EdgeInsets.fromLTRB(
        12 + safe.left,
        8 + safe.top,
        12,
        8 + safe.bottom,
      ),
      // Laid out at full width and clipped: while collapsing, the labels
      // slide out of view instead of overflowing the narrowing rail.
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: width - 24,
          maxWidth: width - 24,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 24),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset(
                        AssetsConstants.images.logo,
                        width: 36,
                        height: 36,
                        fit: BoxFit.cover,
                      ),
                    ),
                    if (expanded) const SizedBox(width: 10),
                    if (expanded)
                      Flexible(
                        child: Text(
                          'LABBY TV',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.palette.textPrimary,
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              for (var i = 0; i < items.length; i++)
                Padding(
                  // Inset so the focused item's lift and outline stay inside
                  // the rail; at full width they ran past its clipped edge
                  // and the outline was cut on the left and right.
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                  child: _RailItem(
                    item: items[i],
                    isSelected: i == selectedIndex,
                    showLabel: expanded,
                    // Opening the app (or coming back) starts on the current tab.
                    autofocus: i == selectedIndex,
                    onTap: () => onSelected(i),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RailItem extends StatelessWidget {
  final FloatingNavItem item;
  final bool isSelected;
  final bool showLabel;
  final bool autofocus;
  final VoidCallback onTap;

  const _RailItem({
    required this.item,
    required this.isSelected,
    required this.showLabel,
    required this.autofocus,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSelected
        ? context.palette.textPrimary
        : context.palette.textSecondary;
    return TvFocusWrapper(
      onTap: onTap,
      autofocus: autofocus,
      borderRadius: 12,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected
              ? AppColors.red.withValues(alpha: 0.2)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            AppSvg(asset: item.icon, width: 22, height: 22, color: color),
            if (showLabel) const SizedBox(width: 12),
            if (showLabel)
              Flexible(
                child: Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 15,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
