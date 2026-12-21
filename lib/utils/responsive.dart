import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Responsive breakpoint separating mobile layout (`< 900px`) from
/// wide Desktop / Web layout (`>= 900px`).
const double kDesktopBreakpoint = 900.0;

bool isDesktopLayout(BuildContext context) {
  return MediaQuery.sizeOf(context).width >= kDesktopBreakpoint;
}

/// Centers content on wide screens and constrains width to [maxWidth]
/// so settings and forms stay readable on 27-inch monitors.
class DesktopCenteredBody extends StatelessWidget {
  const DesktopCenteredBody({
    super.key,
    required this.child,
    this.maxWidth = 900.0,
    this.shrinkWrapHeight = false,
  });

  final Widget child;
  final double maxWidth;

  /// Set to `true` when used inside `Scaffold.bottomNavigationBar` or any
  /// bounded-height container that should wrap its child's intrinsic height
  /// instead of expanding to fill the entire screen height.
  final bool shrinkWrapHeight;

  @override
  Widget build(BuildContext context) {
    if (!isDesktopLayout(context)) {
      return child;
    }
    return Align(
      alignment: Alignment.topCenter,
      heightFactor: shrinkWrapHeight ? 1.0 : null,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Subtle desktop mouse-hover highlight wrapper with pointer cursor.
class DesktopHoverSurface extends StatefulWidget {
  const DesktopHoverSurface({
    super.key,
    required this.child,
    this.borderRadius = 16.0,
    this.onTap,
    this.baseColor = AppColors.surface,
    this.hoverColor = AppColors.surfaceElevated,
    this.baseBorderColor = AppColors.border,
    this.hoverBorderColor = AppColors.accent,
  });

  final Widget child;
  final double borderRadius;
  final VoidCallback? onTap;
  final Color baseColor;
  final Color hoverColor;
  final Color baseBorderColor;
  final Color hoverBorderColor;

  @override
  State<DesktopHoverSurface> createState() => _DesktopHoverSurfaceState();
}

class _DesktopHoverSurfaceState extends State<DesktopHoverSurface> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(widget.borderRadius);
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          color: _hovered ? widget.hoverColor : widget.baseColor,
          borderRadius: radius,
          border: Border.all(
            color: _hovered
                ? widget.hoverBorderColor.withValues(alpha: 0.72)
                : widget.baseBorderColor,
            width: _hovered ? 1.25 : 1.0,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: widget.onTap != null
              ? InkWell(
                  onTap: widget.onTap,
                  borderRadius: radius,
                  child: widget.child,
                )
              : widget.child,
        ),
      ),
    );
  }
}

/// Builds a multi-column responsive grid of natural-height cards using
/// chunked `Row`s (prevents fixed-aspect-ratio clipping on Desktop Web).
List<Widget> buildResponsiveCardRows({
  required List<Widget> items,
  required int columns,
  double horizontalGap = 14.0,
  double verticalGap = 14.0,
}) {
  if (columns <= 1) {
    return [
      for (int i = 0; i < items.length; i++) ...[
        items[i],
        if (i < items.length - 1) SizedBox(height: verticalGap),
      ],
    ];
  }

  final rows = <Widget>[];
  for (int i = 0; i < items.length; i += columns) {
    final rowChildren = <Widget>[];
    for (int col = 0; col < columns; col++) {
      final idx = i + col;
      if (idx < items.length) {
        rowChildren.add(Expanded(child: items[idx]));
      } else {
        rowChildren.add(const Expanded(child: SizedBox.shrink()));
      }
      if (col < columns - 1) {
        rowChildren.add(SizedBox(width: horizontalGap));
      }
    }
    rows.add(
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: rowChildren,
      ),
    );
    if (i + columns < items.length) {
      rows.add(SizedBox(height: verticalGap));
    }
  }
  return rows;
}
