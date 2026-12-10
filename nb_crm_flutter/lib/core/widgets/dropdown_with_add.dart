import 'package:flutter/material.dart';

import 'nb_form_layout.dart';

/// Wraps any dropdown (or form field) with an inline (+) quick-create button.
///
/// When [constrainWidth] is true (default), the row is capped so selects don't
/// stretch full page width on desktop. Pass [maxWidth] to override the cap.
Widget dropdownWithAddButton({
  required Widget child,
  required VoidCallback? onAdd,
  String tooltip = 'Add new',
  bool enabled = true,
  bool constrainWidth = true,
  double maxWidth = NbFormMetrics.dropdownMaxWidth,
}) {
  Widget built = child;
  if (onAdd != null) {
    built = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: child),
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 6),
          child: IconButton(
            tooltip: tooltip,
            onPressed: enabled ? onAdd : null,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ),
      ],
    );
  }
  if (!constrainWidth) return built;
  return NbFormDropdownWidth(maxWidth: maxWidth, child: built);
}
