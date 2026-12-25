import 'dart:math';
import 'dart:ui';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/keyboard/kb_tap.dart';
import 'package:nb_crm_flutter/core/theme/nb_icon.dart';
import 'package:nb_crm_flutter/core/tour/engine/tour_engine.dart';
import 'package:nb_crm_flutter/core/tour/widgets/tour_target.dart';

class RadialMenu extends StatefulWidget {
  final List<RadialMenuItem> items;
  final Color? primaryColor;
  final Color? onPrimaryColor;
  final IconData openIcon;
  final IconData closeIcon;
  final String? tourTargetId;

  const RadialMenu({
    super.key,
    required this.items,
    this.primaryColor,
    this.onPrimaryColor,
    this.openIcon = Icons.apps_rounded,
    this.closeIcon = Icons.close_rounded,
    this.tourTargetId,
  });

  @override
  State<RadialMenu> createState() => _RadialMenuState();
}

class RadialMenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? backgroundColor;
  final Color? foregroundColor;

  RadialMenuItem({
    required this.icon,
    required this.label,
    required this.onTap,
    this.backgroundColor,
    this.foregroundColor,
  });
}

class _RadialMenuState extends State<RadialMenu> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  bool _isOpen = false;
  bool _isStickyHidden = false;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    TourEngine.instance.addListener(_syncTourHighlight);
    _startHideTimer();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncTourHighlight());
  }

  @override
  void dispose() {
    TourEngine.instance.removeListener(_syncTourHighlight);
    _cancelHideTimer();
    _controller.dispose();
    super.dispose();
  }

  bool get _tourIsHighlighting {
    final id = widget.tourTargetId;
    if (id == null || id.isEmpty) return false;
    return TourEngine.instance.snapshot.current?.step.targetId == id;
  }

  void _syncTourHighlight() {
    if (!_tourIsHighlighting) return;
    _cancelHideTimer();
    if (!mounted) return;
    if (_isStickyHidden) {
      setState(() => _isStickyHidden = false);
    }
  }

  void _startHideTimer() {
    _cancelHideTimer();
    if (_isOpen || _isStickyHidden || _tourIsHighlighting) return;
    _hideTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) {
        setState(() {
          _isStickyHidden = true;
        });
      }
    });
  }

  void _cancelHideTimer() {
    _hideTimer?.cancel();
    _hideTimer = null;
  }

  void _resetHideTimer() {
    if (!_isOpen && !_isStickyHidden) {
      _startHideTimer();
    }
  }

  void _toggle() {
    _cancelHideTimer();
    setState(() {
      _isOpen = !_isOpen;
      if (_isOpen) {
        _controller.forward();
      } else {
        _controller.reverse();
        _startHideTimer();
      }
    });
  }

  Widget _buildItem(RadialMenuItem item, int index, int total, BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final bool isMulti = total >= 4;
    final double targetDistance = total >= 5
        ? 230.0
        : isMulti
            ? 205.0
            : (total == 3 ? 175.0 : 155.0);
    // Keep arc inside available viewport space even on compact widths/heights.
    final double maxSafeDistance = min(screen.width - 96.0, screen.height - 165.0).clamp(120.0, targetDistance);
    final double distance = min(targetDistance, maxSafeDistance);
    // Strictly keep angles within [pi, 1.5 * pi] (left to straight-up above FAB)
    // so items never drift right of the FAB or clip off the right screen edge.
    final double startAngle = total >= 4 ? pi : (total == 3 ? pi + 0.06 : pi + 0.14);
    final double endAngle = total >= 4 ? (1.5 * pi) : (total == 3 ? 1.47 * pi : 1.42 * pi);
    final double angle = total > 1
        ? startAngle + (endAngle - startAngle) * (index / (total - 1))
        : (startAngle + endAngle) / 2;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final double animValue = Curves.easeOutBack.transform(_controller.value);
        final double x = cos(angle) * distance * animValue;
        final double y = sin(angle) * distance * animValue;

        return Positioned(
          // Concentric with main 58x58 FAB at (right: 20, bottom: 95) -> center (49, 124).
          right: 22 - x,
          bottom: 97 - y,
          child: IgnorePointer(
            ignoring: !_isOpen,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
              Transform.scale(
                scale: _controller.value,
                child: Opacity(
                  opacity: _controller.value.clamp(0.0, 1.0),
                  child: Container(
                    width: 54,
                    height: 54,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [
                          item.backgroundColor ?? Theme.of(context).colorScheme.surface,
                          (item.backgroundColor ?? Theme.of(context).colorScheme.surface).withValues(alpha: 0.9),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 5),
                        ),
                      ],
                      border: Border.all(
                        color: Theme.of(context).dividerColor.withValues(alpha: 0.08),
                        width: 1.5,
                      ),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      shape: const CircleBorder(),
                      child: InkWell(
                        onTap: () {
                          _toggle();
                          item.onTap();
                        },
                        customBorder: const CircleBorder(),
                        child: Center(
                          child: NbIcon(
                            item.icon,
                            size: 22,
                            color: item.foregroundColor ?? Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (item.label.isNotEmpty)
                Positioned(
                  top: 58,
                  child: Transform.scale(
                    scale: _controller.value,
                    child: Opacity(
                      opacity: _controller.value.clamp(0.0, 1.0),
                      child: Container(
                        constraints: const BoxConstraints(maxWidth: 70),
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF1E1E1E)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                          border: Border.all(
                            color: Theme.of(context).dividerColor.withValues(alpha: 0.06),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          item.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 10,
                            height: 1.15,
                            letterSpacing: 0.2,
                            color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeColor = widget.primaryColor ?? Theme.of(context).colorScheme.primary;
    final onThemeColor = widget.onPrimaryColor ?? Theme.of(context).colorScheme.onPrimary;

    return Stack(
      alignment: Alignment.bottomRight,
      clipBehavior: Clip.none,
      children: [
        // Background overlay with blur
        if (_isOpen)
          Positioned.fill(
            child: GestureDetector(
              onTap: _toggle,
              child: TweenAnimationBuilder<double>(
                duration: const Duration(milliseconds: 250),
                tween: Tween(begin: 0.0, end: 1.0),
                builder: (context, value, child) {
                  return BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 5 * value, sigmaY: 5 * value),
                    child: Container(
                      color: Theme.of(context).brightness == Brightness.dark
                              ? Colors.black.withValues(alpha: 0.4 * value)
                              : Colors.white.withValues(alpha: 0.3 * value),
                    ),
                  );
                },
              ),
            ),
          ),
        // Items
        ...List.generate(widget.items.length, (index) {
          return _buildItem(widget.items[index], index, widget.items.length, context);
        }),
        
        // Sticky chevron tab (slides in from the right when the main button is hidden)
        AnimatedPositioned(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          right: _isStickyHidden ? 0 : -60,
          bottom: 100,
          child: KbTap(
            onTap: () {
              setState(() {
                _isStickyHidden = false;
              });
              _startHideTimer();
            },
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(12),
              bottomLeft: Radius.circular(12),
            ),
            child: Container(
              width: 28,
              height: 48,
              decoration: BoxDecoration(
                color: themeColor,
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(12),
                  bottomLeft: Radius.circular(12),
                ),
                boxShadow: [
                  BoxShadow(
                    color: themeColor.withValues(alpha: 0.3),
                    blurRadius: 8,
                    offset: const Offset(-2, 2),
                  ),
                ],
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                  width: 1,
                ),
              ),
              child: NbIcon(
                Icons.chevron_left_rounded,
                color: onThemeColor,
                size: 20,
              ),
            ),
          ),
        ),

        // Main circular button (slides off-screen to the right when hidden)
        AnimatedPositioned(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
          right: _isStickyHidden ? -80 : 20,
          bottom: 95,
          child: MouseRegion(
            onHover: (_) => _resetHideTimer(),
            child: GestureDetector(
              onTapDown: (_) => _resetHideTimer(),
              child: _wrapTourTarget(
                child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [
                      themeColor,
                      themeColor.withValues(alpha: 0.9),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: themeColor.withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 5),
                    ),
                  ],
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.15),
                    width: 1.5,
                  ),
                ),
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    onTap: _toggle,
                    customBorder: const CircleBorder(),
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) {
                        return Transform.rotate(
                          angle: _controller.value * (pi / 2),
                          child: NbIcon(
                            _isOpen ? widget.closeIcon : widget.openIcon,
                            color: onThemeColor,
                            size: 26,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _wrapTourTarget({required Widget child}) {
    final id = widget.tourTargetId;
    if (id == null || id.isEmpty) return child;
    return TourTarget(id: id, child: child);
  }
}
