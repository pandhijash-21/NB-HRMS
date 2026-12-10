import 'package:flutter/material.dart';

import '../theme/app_breakpoints.dart';

/// Shared form layout primitives (visual only — no validation / data changes).
abstract final class NbFormMetrics {
  /// Comfortable reading width for data-entry forms on desktop.
  static const double formMaxWidth = 920;

  /// Default max width for select / lookup controls so they don't stretch edge-to-edge.
  static const double dropdownMaxWidth = 360;

  /// Slightly wider slot for searchable selects with longer labels.
  static const double searchableMaxWidth = 420;

  static const double sectionGap = 14;
  static const double fieldGap = 12;
}

/// Centers scrollable form content with a sensible max width on wide screens.
class NbFormBody extends StatelessWidget {
  const NbFormBody({
    super.key,
    required this.child,
    this.maxWidth = NbFormMetrics.formMaxWidth,
    this.padding,
    this.controller,
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final pad = padding ?? AppBreakpoints.pagePadding(context).copyWith(bottom: 32);

    return LayoutBuilder(
      builder: (context, constraints) {
        final view = SingleChildScrollView(
          controller: controller,
          padding: pad,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: child,
            ),
          ),
        );

        // When embedded (e.g. inside another scroll view), just constrain.
        if (constraints.maxHeight == double.infinity) {
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Padding(padding: pad, child: child),
            ),
          );
        }
        return view;
      },
    );
  }
}

/// Themed card/section wrapper for grouping related fields.
class NbFormSection extends StatelessWidget {
  const NbFormSection({
    super.key,
    required this.child,
    this.title,
    this.subtitle,
    this.trailing,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF3D3834) : const Color(0xFFE2E8F0);
    final surface = isDark ? const Color(0xFF1E1B18) : Colors.white;

    return Padding(
      padding: margin,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: border),
        ),
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null || trailing != null) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (title != null)
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title!,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                              ),
                            ),
                            if (subtitle != null) ...[
                              const SizedBox(height: 4),
                              Text(
                                subtitle!,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurface.withValues(alpha: 0.65),
                                ),
                              ),
                            ],
                          ],
                        ),
                      )
                    else
                      const Spacer(),
                    if (trailing != null) trailing!,
                  ],
                ),
                const SizedBox(height: 14),
              ],
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Multi-column field grid that preserves reading order (row-major L→R, T→B).
///
/// Collapses to a single column on narrow widths. Each child fills its cell;
/// use [NbFormDropdownWidth] inside a cell when a control should stay narrower
/// than the cell on ultra-wide layouts.
class NbFormGrid extends StatelessWidget {
  const NbFormGrid({
    super.key,
    required this.children,
    this.columns,
    this.spacing = NbFormMetrics.fieldGap,
    this.runSpacing = NbFormMetrics.fieldGap,
    this.minColumnWidth = 260,
    this.maxColumns = 2,
  });

  final List<Widget> children;
  final int? columns;
  final double spacing;
  final double runSpacing;
  final double minColumnWidth;
  final int maxColumns;

  int _resolveColumns(double width) {
    if (columns != null) return columns!.clamp(1, maxColumns);
    if (width < AppBreakpoints.phone) return 1;
    final byWidth = ((width + spacing) / (minColumnWidth + spacing)).floor();
    return byWidth.clamp(1, maxColumns);
  }

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = _resolveColumns(constraints.maxWidth);
        if (cols <= 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: runSpacing),
                children[i],
              ],
            ],
          );
        }

        final cellWidth =
            (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: [
            for (final child in children)
              SizedBox(width: cellWidth, child: child),
          ],
        );
      },
    );
  }
}

/// Left-aligned width cap for dropdown / select controls (keeps "+" buttons aligned).
///
/// On narrow parents the child still expands to the available width.
class NbFormDropdownWidth extends StatelessWidget {
  const NbFormDropdownWidth({
    super.key,
    required this.child,
    this.maxWidth = NbFormMetrics.dropdownMaxWidth,
    this.alignment = Alignment.centerLeft,
  });

  final Widget child;
  final double maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Vertical stack of fields with consistent gaps (single column).
class NbFormFieldStack extends StatelessWidget {
  const NbFormFieldStack({
    super.key,
    required this.children,
    this.gap = NbFormMetrics.fieldGap,
  });

  final List<Widget> children;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[
          if (i > 0) SizedBox(height: gap),
          children[i],
        ],
      ],
    );
  }
}
