import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';

import '../controllers/bottom_nav_controller.dart';
import 'floating_nav_bar.dart';
import 'tv_nav_rail.dart';

/// Android TV layout: navigation rail on the left, the selected tab beside
/// it.
///
/// Client feedback (Android TV V1): the side panel should collapse while
/// browsing, and Right from the menu landed on whatever was geometrically
/// closest (often a far-away "See All"). Now:
/// - the rail shows icons only while focus is in the content and opens up
///   (with labels) when focus comes back to it;
/// - Right from the rail returns to where the viewer was on this tab, or the
///   tab's first item on the first visit.
/// Where Right from the rail lands on a tab's first visit: the left-most
/// column of the page, top-most in it (the first poster, the search box),
/// not small header buttons like the bell or "See All" that sit first in
/// reading order or nearest to the rail item.
FocusNode? firstContentItem(Iterable<FocusNode> nodes, {Rect? visible}) {
  final area = visible;
  final candidates = nodes
      .where((n) => n.canRequestFocus && n.context != null && !n.skipTraversal)
      .where((n) => area == null || area.overlaps(n.rect))
      .toList();
  if (candidates.isEmpty) return null;
  return pickFirstContentRect<FocusNode>(candidates, (n) => n.rect);
}

/// Left-most column first (within [columnSlack] points), then top-most.
T pickFirstContentRect<T>(
  List<T> items,
  Rect Function(T) rectOf, {
  double columnSlack = 40,
}) {
  final minLeft = items
      .map((i) => rectOf(i).left)
      .reduce((a, b) => a < b ? a : b);
  final column =
      items.where((i) => rectOf(i).left <= minLeft + columnSlack).toList()
        ..sort((a, b) => rectOf(a).top.compareTo(rectOf(b).top));
  return column.first;
}

class TvShell extends StatefulWidget {
  final BottomNavController controller;
  final List<FloatingNavItem> items;
  final List<Widget> pages;

  const TvShell({
    super.key,
    required this.controller,
    required this.items,
    required this.pages,
  });

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  final FocusScopeNode _content = FocusScopeNode(debugLabel: 'TvContent');
  final FocusScopeNode _rail = FocusScopeNode(debugLabel: 'TvRail');
  bool _railHasFocus = true;
  Worker? _tabWorker;

  @override
  void initState() {
    super.initState();
    // Back on a tab switches to Home and rebuilds the page under the focus,
    // which left nothing focused (the remote seemed dead until a key press
    // landed somewhere random). Put focus on the new tab's rail item.
    _tabWorker = ever<int>(widget.controller.selectedIndex, (_) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _recoverFocus());
    });
  }

  void _recoverFocus() {
    if (!mounted) return;
    final current = FocusManager.instance.primaryFocus;
    final lost =
        current == null ||
        current.context == null ||
        !(_rail.hasFocus || _content.hasFocus);
    if (!lost) return;
    final items = _rail.traversalDescendants
        .where((n) => n.canRequestFocus)
        .toList();
    final index = widget.controller.selectedIndex.value;
    if (index < items.length) items[index].requestFocus();
  }

  @override
  void dispose() {
    _tabWorker?.dispose();
    _content.dispose();
    _rail.dispose();
    super.dispose();
  }

  /// Right from the rail: back to the last focused item on this tab, else
  /// its first item in reading order (top-left), not the nearest one.
  KeyEventResult _onRailKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowRight) {
      return KeyEventResult.ignored;
    }
    final remembered = _content.focusedChild;
    if (remembered != null && remembered.context != null) {
      remembered.requestFocus();
      return KeyEventResult.handled;
    }
    final first = firstContentItem(_content.traversalDescendants);
    if (first != null) {
      first.requestFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// The content is its own focus scope (so Right can return to the
  /// remembered item), which also stops Left at the page's edge. Left with
  /// nothing further left on the page goes to the rail.
  KeyEventResult _onContentKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowLeft) {
      return KeyEventResult.ignored;
    }
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.focusInDirection(TraversalDirection.left)) {
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) return KeyEventResult.handled;
    final railItem =
        _rail.focusedChild ??
        ReadingOrderTraversalPolicy().findFirstFocus(_rail);
    railItem?.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onFocusChange: (has) => setState(() => _railHasFocus = has),
            onKeyEvent: _onRailKey,
            child: FocusScope(
              node: _rail,
              child: Obx(
                () => TvNavRail(
                  items: widget.items,
                  selectedIndex: controller.selectedIndex.value,
                  expanded: _railHasFocus,
                  onSelected: controller.changeIndex,
                ),
              ),
            ),
          ),
          Expanded(
            // The rail already covers the left edge, so only the top, right
            // and bottom need the overscan-safe margin.
            child: SafeArea(
              left: false,
              child: Builder(
                builder: (context) => MediaQuery.removePadding(
                  context: context,
                  removeLeft: true,
                  removeTop: true,
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _onContentKey,
                    child: FocusScope(
                      node: _content,
                      child: Obx(
                        () => KeyedSubtree(
                          // A new tab starts with no remembered focus.
                          key: ValueKey(controller.selectedIndex.value),
                          child: widget.pages[controller.selectedIndex.value],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
