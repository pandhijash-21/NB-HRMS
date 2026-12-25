import 'package:flutter/material.dart';

/// Makes a custom tap target keyboard-focusable (Tab / arrows / Enter / Space).
class KbTap extends StatelessWidget {
  const KbTap({
    super.key,
    required this.child,
    this.onTap,
    this.onDoubleTap,
    this.borderRadius,
    this.customBorder,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final BorderRadius? borderRadius;
  final ShapeBorder? customBorder;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final canTap = enabled && (onTap != null || onDoubleTap != null);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: canTap ? onTap : null,
        onDoubleTap: canTap ? onDoubleTap : null,
        borderRadius: borderRadius,
        customBorder: customBorder,
        canRequestFocus: canTap,
        child: child,
      ),
    );
  }
}
