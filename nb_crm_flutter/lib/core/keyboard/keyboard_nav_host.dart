import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide keyboard navigation: Tab/arrows move focus, focused control gets a
/// shadow ring, and lists can be traversed with arrow keys.
class KeyboardNavHost extends StatefulWidget {
  const KeyboardNavHost({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardNavHost> createState() => _KeyboardNavHostState();
}

class _FocusItem {
  _FocusItem(this.node, this.rect);

  final FocusNode node;
  final Rect rect;
}

class _KeyboardNavHostState extends State<KeyboardNavHost> {
  final GlobalKey _hostKey = GlobalKey();
  Rect? _highlightRect;
  bool _keyboardMode = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
    if (kIsWeb ||
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS) {
      // Keep rings visible while using a keyboard/mouse desktop session.
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      _keyboardMode = true;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncHighlight());
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_onFocusChanged);
    super.dispose();
  }

  void _onFocusChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureFocusedVisible();
      _syncHighlight();
    });
  }

  bool _isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _ensureFocusedVisible() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      alignment: 0.35,
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOutCubic,
    );
  }

  void _syncHighlight() {
    if (!_keyboardMode) {
      if (_highlightRect != null) setState(() => _highlightRect = null);
      return;
    }
    final hostBox = _hostKey.currentContext?.findRenderObject() as RenderBox?;
    final focus = FocusManager.instance.primaryFocus;
    final focusCtx = focus?.context;
    final focusBox = focusCtx?.findRenderObject();
    if (hostBox == null ||
        !hostBox.hasSize ||
        focus == null ||
        focus is FocusScopeNode ||
        focusBox is! RenderBox ||
        !focusBox.hasSize ||
        !focusBox.attached) {
      if (_highlightRect != null) setState(() => _highlightRect = null);
      return;
    }

    final global = focusBox.localToGlobal(Offset.zero) & focusBox.size;
    final localOrigin = hostBox.globalToLocal(global.topLeft);
    final rect = localOrigin & global.size;
    final hostSize = hostBox.size;
    // Skip huge root scopes / full-screen shells.
    if (rect.width >= hostSize.width * 0.96 &&
        rect.height >= hostSize.height * 0.88) {
      if (_highlightRect != null) setState(() => _highlightRect = null);
      return;
    }
    if (_highlightRect != rect) {
      setState(() => _highlightRect = rect.inflate(3));
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isArrow = key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (!isArrow) return KeyEventResult.ignored;

    _keyboardMode = true;
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;

    // Leave caret / text selection alone.
    if (_isTextInputFocused()) return KeyEventResult.ignored;

    // Ctrl/Cmd + arrows keep native page scrolling.
    final mods = HardwareKeyboard.instance.logicalKeysPressed;
    final ctrl = mods.contains(LogicalKeyboardKey.controlLeft) ||
        mods.contains(LogicalKeyboardKey.controlRight) ||
        mods.contains(LogicalKeyboardKey.metaLeft) ||
        mods.contains(LogicalKeyboardKey.metaRight);
    if (ctrl) return KeyEventResult.ignored;

    final dir = switch (key) {
      LogicalKeyboardKey.arrowUp => TraversalDirection.up,
      LogicalKeyboardKey.arrowDown => TraversalDirection.down,
      LogicalKeyboardKey.arrowLeft => TraversalDirection.left,
      _ => TraversalDirection.right,
    };

    if (_moveFocus(dir)) {
      _syncHighlight();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _moveFocus(TraversalDirection dir) {
    _ensurePrimaryFocus();
    final primary = FocusManager.instance.primaryFocus;
    final primaryCtx = primary?.context;
    if (primary == null || primaryCtx == null) return false;

    final vertical =
        dir == TraversalDirection.up || dir == TraversalDirection.down;
    final scrollable = _nearestScrollable(
      primaryCtx,
      vertical ? Axis.vertical : Axis.horizontal,
    );

    final searchRoot = scrollable?.context ?? primaryCtx;
    final items = _collectFocusable(searchRoot);
    if (items.length >= 2) {
      final next = _pickNeighbor(items, primary, dir);
      if (next != null) {
        next.node.requestFocus();
        return true;
      }
    }

    // Fall back to geometric directional focus (sidebar ↔ content, grids).
    return primary.focusInDirection(dir);
  }

  void _ensurePrimaryFocus() {
    final primary = FocusManager.instance.primaryFocus;
    if (primary != null && primary is! FocusScopeNode && primary.context != null) {
      return;
    }
    final hostCtx = _hostKey.currentContext;
    if (hostCtx == null) return;
    final items = _collectFocusable(hostCtx);
    if (items.isEmpty) return;
    items.sort((a, b) {
      final dy = a.rect.top.compareTo(b.rect.top);
      return dy != 0 ? dy : a.rect.left.compareTo(b.rect.left);
    });
    items.first.node.requestFocus();
  }

  ScrollableState? _nearestScrollable(BuildContext ctx, Axis axis) {
    ScrollableState? found;
    ctx.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final state = element.state as ScrollableState;
        if (axisDirectionToAxis(state.axisDirection) == axis) {
          found = state;
          return false;
        }
      }
      return true;
    });
    return found;
  }

  List<_FocusItem> _collectFocusable(BuildContext root) {
    final items = <_FocusItem>[];
    final seen = <FocusNode>{};

    void visit(Element element) {
      final widget = element.widget;
      if (widget is Focus && widget is! FocusScope) {
        FocusNode? node;
        if (element is StatefulElement) {
          try {
            final dynamic state = element.state;
            final dynamic n = state.focusNode;
            if (n is FocusNode) node = n;
          } catch (_) {}
        }
        if (node == null) {
          element.visitChildElements((level1) {
            level1.visitChildElements((level2) {
              node ??= Focus.maybeOf(level2);
              level2.visitChildElements((level3) {
                node ??= Focus.maybeOf(level3);
              });
            });
          });
        }
        final n = node;
        if (n != null &&
            seen.add(n) &&
            n.canRequestFocus &&
            !n.skipTraversal &&
            n.context != null) {
          final ro = n.context!.findRenderObject();
          if (ro is RenderBox && ro.hasSize && ro.attached && ro.size.height > 0) {
            final rect = ro.localToGlobal(Offset.zero) & ro.size;
            if (rect.width > 2 && rect.height > 2) {
              items.add(_FocusItem(n, rect));
            }
          }
        }
      }
      element.visitChildren(visit);
    }

    root.visitChildElements(visit);
    return items;
  }

  _FocusItem? _pickNeighbor(
    List<_FocusItem> items,
    FocusNode primary,
    TraversalDirection dir,
  ) {
    _FocusItem? current;
    for (final item in items) {
      if (item.node == primary || item.node.hasFocus) {
        current = item;
        break;
      }
    }
    current ??= () {
      for (final item in items) {
        final ctx = primary.context;
        final itemCtx = item.node.context;
        if (ctx == null || itemCtx == null) continue;
        var match = false;
        ctx.visitAncestorElements((el) {
          if (el == itemCtx) {
            match = true;
            return false;
          }
          return true;
        });
        if (match) return item;
      }
      return null;
    }();
    if (current == null) return null;

    final c = current.rect;
    _FocusItem? best;
    var bestScore = double.infinity;
    for (final item in items) {
      if (identical(item.node, current.node)) continue;
      final r = item.rect;
      late final double score;
      switch (dir) {
        case TraversalDirection.down:
          if (r.center.dy <= c.center.dy + 4) continue;
          score = (r.center.dy - c.center.dy) * 3 +
              (r.center.dx - c.center.dx).abs();
        case TraversalDirection.up:
          if (r.center.dy >= c.center.dy - 4) continue;
          score = (c.center.dy - r.center.dy) * 3 +
              (r.center.dx - c.center.dx).abs();
        case TraversalDirection.right:
          if (r.center.dx <= c.center.dx + 4) continue;
          score = (r.center.dx - c.center.dx) * 3 +
              (r.center.dy - c.center.dy).abs();
        case TraversalDirection.left:
          if (r.center.dx >= c.center.dx - 4) continue;
          score = (c.center.dx - r.center.dx) * 3 +
              (r.center.dy - c.center.dy).abs();
      }
      if (score < bestScore) {
        bestScore = score;
        best = item;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final ring = isDark ? const Color(0xFFC5A059) : const Color(0xFF0F766E);
    final glow = ring.withValues(alpha: isDark ? 0.55 : 0.38);

    return NotificationListener<ScrollNotification>(
      onNotification: (_) {
        if (_keyboardMode) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _syncHighlight();
          });
        }
        return false;
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: Stack(
          key: _hostKey,
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_highlightRect != null)
              Positioned.fromRect(
                rect: _highlightRect!,
                child: IgnorePointer(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 90),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: ring, width: 2),
                      boxShadow: [
                        BoxShadow(
                          color: glow,
                          blurRadius: 16,
                          spreadRadius: 1,
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.12),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
