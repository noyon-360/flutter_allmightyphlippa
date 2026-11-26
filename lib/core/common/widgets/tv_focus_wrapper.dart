import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../utils/tv_device.dart';
import '../../constants/app_colors.dart';

class TvFocusWrapper extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final double borderRadius;
  final FocusNode? focusNode;
  final bool autofocus;

  /// Space around the item that stays outside the focus outline (e.g. the
  /// gap to the next card in a row). Putting it inside the child made the
  /// outline wrap the gap too.
  final EdgeInsetsGeometry? margin;

  /// Border shown while focused; override it where the child is already red
  /// (e.g. a selected chip) so the focus ring stays visible.
  final Color focusColor;

  const TvFocusWrapper({
    super.key,
    required this.child,
    this.onTap,
    this.borderRadius = 8.0,
    this.focusNode,
    this.autofocus = false,
    this.focusColor = AppColors.red,
    this.margin,
  });

  @override
  State<TvFocusWrapper> createState() => _TvFocusWrapperState();
}

class _TvFocusWrapperState extends State<TvFocusWrapper> {
  bool _isFocused = false;

  /// How much the item grows when focused. Wide items (search boxes, menu
  /// rows, episode rows) fill their area, so growing pushed their outline
  /// past its edges and it was cut off on the left and right; they keep their
  /// size and show the outline only.
  double _focusScale = 1.05;
  static const double _wideItem = 400;

  Widget _phoneFocus() => AnimatedContainer(
    duration: const Duration(milliseconds: 200),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      border: Border.all(
        color: _isFocused ? widget.focusColor : Colors.transparent,
        width: 2,
      ),
    ),
    child: widget.child,
  );

  /// TV (client: "fix inconsistent highlighting"): one look everywhere,
  /// readable from the sofa: a white outline (red is already used for
  /// selected chips and tabs, so a red ring disappeared on them), a slight
  /// lift and a soft glow.
  Widget _tvFocus() => AnimatedScale(
    scale: _isFocused ? _focusScale : 1,
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOut,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: _isFocused ? Colors.white : Colors.transparent,
          width: 3,
        ),
        boxShadow: _isFocused
            ? [
                BoxShadow(
                  color: Colors.white.withValues(alpha: 0.25),
                  blurRadius: 14,
                  // Outside only: a normal shadow also shows through the
                  // transparent parts inside the box as a grey fill.
                  blurStyle: BlurStyle.outer,
                ),
              ]
            : const [],
      ),
      child: widget.child,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final inkWell = InkWell(
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      // The border below is the focus indicator; skip the theme's fill.
      focusColor: Colors.transparent,
      onFocusChange: (hasFocus) {
        // Focus changes after layout, so the item's size is known here.
        final width = (context.findRenderObject() as RenderBox?)?.size.width;
        setState(() {
          _isFocused = hasFocus;
          _focusScale = (width ?? 0) > _wideItem ? 1.0 : 1.05;
        });
        if (hasFocus) {
          Scrollable.ensureVisible(
            context,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            alignment: 0.5,
          );
        }
      },
      onTap: widget.onTap,
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: TvDevice.isTv ? _tvFocus() : _phoneFocus(),
    );
    final margin = widget.margin;
    return margin == null ? inkWell : Padding(padding: margin, child: inkWell);
  }
}
