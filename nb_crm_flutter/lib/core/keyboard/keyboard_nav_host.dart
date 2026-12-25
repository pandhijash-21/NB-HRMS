import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide keyboard navigation: Tab/arrows move focus and lists can be
/// traversed with arrow keys.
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
  Rect? _tabHighlightRect;
  bool _tabNavigation = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_onFocusChanged);
    FocusManager.instance.highlightStrategy = FocusHighlightStrategy.automatic;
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
      _syncTabHighlight();
    });
  }

  RenderBox? _boxForFocus(FocusNode focus) {
    final ctx = focus.context;
    if (ctx == null) return null;
    RenderBox? decorator;
    RenderBox? ink;
    ctx.visitAncestorElements((el) {
      final ro = el.renderObject;
      if (ro is! RenderBox || !ro.hasSize || !ro.attached) return true;
      if (el.widget is InputDecorator) {
        decorator = ro;
        return false;
      }
      if (ink == null && (el.widget is InkWell || el.widget is InkResponse)) {
        ink = ro;
      }
      return true;
    });
    if (decorator != null) return decorator;
    if (ink != null) return ink;
    final self = ctx.findRenderObject();
    return self is RenderBox ? self : null;
  }

  void _syncTabHighlight() {
    if (!_tabNavigation) {
      if (_tabHighlightRect != null) setState(() => _tabHighlightRect = null);
      return;
    }
    final hostBox = _hostKey.currentContext?.findRenderObject() as RenderBox?;
    final focus = FocusManager.instance.primaryFocus;
    final focusBox = focus == null ? null : _boxForFocus(focus);
    if (hostBox == null ||
        !hostBox.hasSize ||
        focus == null ||
        focus is FocusScopeNode ||
        focusBox is! RenderBox ||
        !focusBox.hasSize ||
        !focusBox.attached) {
      if (_tabHighlightRect != null) setState(() => _tabHighlightRect = null);
      return;
    }
    final global = focusBox.localToGlobal(Offset.zero) & focusBox.size;
    final rect = hostBox.globalToLocal(global.topLeft) & global.size;
    final hostSize = hostBox.size;
    if (rect.width >= hostSize.width * 0.96 &&
        rect.height >= hostSize.height * 0.88) {
      if (_tabHighlightRect != null) setState(() => _tabHighlightRect = null);
      return;
    }
    final next = rect.inflate(2);
    if (_tabHighlightRect != next) setState(() => _tabHighlightRect = next);
  }

  bool _isTextInputFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.widget is EditableText) return true;
    return ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _widgetNameLooksLike(String name, List<String> needles) {
    for (final needle in needles) {
      if (name.contains(needle)) return true;
    }
    return false;
  }

  bool _focusTreeContains(List<String> needles) {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (_widgetNameLooksLike(ctx.widget.runtimeType.toString(), needles)) {
      return true;
    }
    var found = false;
    ctx.visitAncestorElements((el) {
      if (_widgetNameLooksLike(el.widget.runtimeType.toString(), needles)) {
        found = true;
        return false;
      }
      return true;
    });
    return found;
  }

  bool _isDropdownMenuFocused() {
    return _focusTreeContains(const [
      '_DropdownMenu',
      '_DropdownMenuItemButton',
      '_DropdownRoute',
    ]);
  }

  bool _isDropdownLikeFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    if (ctx.findAncestorWidgetOfExactType<DropdownButton>() != null) {
      return true;
    }
    if (ctx.widget is DropdownButton) return true;
    if (ctx.findAncestorWidgetOfExactType<NbKeyboardDropdownMarker>() != null) {
      return true;
    }
    return _focusTreeContains(const ['DropdownButton', 'PopupMenuButton']);
  }

  void _activateFocused() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return;
    Actions.maybeInvoke(ctx, const ActivateIntent());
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

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.tab) {
      _tabNavigation = true;
      return KeyEventResult.ignored;
    }

    final isArrow =
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;
    if (!isArrow) return KeyEventResult.ignored;

    // Leave caret / text selection alone. Suggestion lists use arrows
    // while the text field stays focused.
    if (_isTextInputFocused()) return KeyEventResult.ignored;
    // Open native dropdown menus move between items with arrows.
    if (_isDropdownMenuFocused()) return KeyEventResult.ignored;
    // Closed dropdowns open with Up/Down so the list can be traversed.
    if (_isDropdownLikeFocused()) {
      if (event is KeyDownEvent &&
          (key == LogicalKeyboardKey.arrowDown ||
              key == LogicalKeyboardKey.arrowUp)) {
        _activateFocused();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Ctrl/Cmd + arrows keep native page scrolling.
    final mods = HardwareKeyboard.instance.logicalKeysPressed;
    final ctrl =
        mods.contains(LogicalKeyboardKey.controlLeft) ||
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
    if (primary != null &&
        primary is! FocusScopeNode &&
        primary.context != null) {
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
          if (ro is RenderBox &&
              ro.hasSize &&
              ro.attached &&
              ro.size.height > 0) {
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
          score =
              (r.center.dy - c.center.dy) * 3 +
              (r.center.dx - c.center.dx).abs();
        case TraversalDirection.up:
          if (r.center.dy >= c.center.dy - 4) continue;
          score =
              (c.center.dy - r.center.dy) * 3 +
              (r.center.dx - c.center.dx).abs();
        case TraversalDirection.right:
          if (r.center.dx <= c.center.dx + 4) continue;
          score =
              (r.center.dx - c.center.dx) * 3 +
              (r.center.dy - c.center.dy).abs();
        case TraversalDirection.left:
          if (r.center.dx >= c.center.dx - 4) continue;
          score =
              (c.center.dx - r.center.dx) * 3 +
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
    final tint = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF0F172A).withValues(alpha: 0.05);
    final edge = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : const Color(0xFF0F172A).withValues(alpha: 0.16);

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) {
        if (_tabNavigation || _tabHighlightRect != null) {
          setState(() {
            _tabNavigation = false;
            _tabHighlightRect = null;
          });
        }
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (_) {
          if (_tabNavigation) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _syncTabHighlight();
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
              if (_tabHighlightRect != null)
                Positioned.fromRect(
                  rect: _tabHighlightRect!,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tint,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: edge, width: 1),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Marks searchable dropdowns so arrow keys open/navigate the picker
/// instead of moving page focus.
class NbKeyboardDropdownMarker extends InheritedWidget {
  const NbKeyboardDropdownMarker({super.key, required super.child});

  static bool exists(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NbKeyboardDropdownMarker>() !=
      null;

  @override
  bool updateShouldNotify(covariant NbKeyboardDropdownMarker oldWidget) =>
      false;
}

/// Tab-focusable dropdown trigger that opens with Enter, Space, or arrows.
class NbKeyboardDropdownTarget extends StatefulWidget {
  const NbKeyboardDropdownTarget({
    super.key,
    required this.child,
    required this.onOpen,
    this.focusNode,
    this.autofocus = false,
    this.borderRadius,
  });

  final Widget child;
  final Future<void> Function()? onOpen;
  final FocusNode? focusNode;
  final bool autofocus;
  final BorderRadius? borderRadius;

  @override
  State<NbKeyboardDropdownTarget> createState() =>
      _NbKeyboardDropdownTargetState();
}

class _NbKeyboardDropdownTargetState extends State<NbKeyboardDropdownTarget> {
  bool _opening = false;

  Future<void> _open() async {
    final open = widget.onOpen;
    if (open == null || _opening) return;
    _opening = true;
    try {
      await open();
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onOpen != null;
    return NbKeyboardDropdownMarker(
      child: Actions(
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (intent) {
              _open();
              return null;
            },
          ),
          ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
            onInvoke: (intent) {
              _open();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          canRequestFocus: enabled,
          skipTraversal: !enabled,
          onKeyEvent: (node, event) {
            if (!enabled) return KeyEventResult.ignored;
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            final key = event.logicalKey;
            final open =
                key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.numpadEnter ||
                key == LogicalKeyboardKey.space ||
                key == LogicalKeyboardKey.arrowDown ||
                key == LogicalKeyboardKey.arrowUp;
            if (!open) return KeyEventResult.ignored;
            _open();
            return KeyEventResult.handled;
          },
          child: InkWell(
            canRequestFocus: false,
            onTap: enabled ? _open : null,
            borderRadius: widget.borderRadius ?? BorderRadius.circular(10),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}
