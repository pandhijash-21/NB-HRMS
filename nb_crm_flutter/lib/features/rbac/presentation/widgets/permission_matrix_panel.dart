import 'package:flutter/material.dart';

import '../../domain/rbac_models.dart';

enum PermissionMatrixMode { role, employee }

/// Shared permission matrix: suite tabs, search, parent accordion, 7-column checkbox grid.
class PermissionMatrixPanel extends StatefulWidget {
  const PermissionMatrixPanel.role({
    super.key,
    required this.catalog,
    required this.roleFlags,
    required this.onRolePatch,
    this.leading,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    this.readOnly = false,
    this.readOnlyMessage,
    this.showScopeDropdown = true,
  })  : mode = PermissionMatrixMode.role,
        roleBaseline = null,
        overridesByKey = null,
        employeeViewScope = null,
        roleScope = null,
        onEmployeePatch = null;

  const PermissionMatrixPanel.employee({
    super.key,
    required this.catalog,
    required this.roleBaseline,
    required this.overridesByKey,
    required this.onEmployeePatch,
    this.leading,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
    this.employeeViewScope,
    this.roleScope,
    this.readOnly = false,
    this.readOnlyMessage,
    this.showScopeDropdown = true,
  })  : mode = PermissionMatrixMode.employee,
        roleFlags = null,
        onRolePatch = null;

  final PermissionMatrixMode mode;
  final PermissionCatalogTree catalog;
  final bool readOnly;
  final String? readOnlyMessage;
  final bool showScopeDropdown;

  /// Optional content above suite tabs (role/employee summary card).
  final Widget? leading;

  /// Outer padding when this panel owns the [CustomScrollView].
  final EdgeInsets padding;

  /// Role mode: current bool flags keyed by module.
  final Map<String, ModulePermission>? roleFlags;
  final Future<void> Function(String moduleKey, Map<String, dynamic> patch)?
      onRolePatch;

  /// Employee mode: role baseline action map + overrides.
  final Map<String, List<String>>? roleBaseline;
  final Map<String, UserModuleOverride>? overridesByKey;
  final EmployeeViewScope? employeeViewScope;
  final EmployeeViewScope? roleScope;
  final Future<void> Function(String moduleKey, Map<String, dynamic> patch)?
      onEmployeePatch;

  static const suiteTabs = ['HRMS', 'CRM', 'ERP', 'COLLABORATION'];

  @override
  State<PermissionMatrixPanel> createState() => _PermissionMatrixPanelState();
}

class _PermissionMatrixPanelState extends State<PermissionMatrixPanel> {
  String _suite = 'HRMS';
  String _search = '';
  final _searchCtrl = TextEditingController();
  final Set<String> _expanded = {};
  final Set<String> _busy = {};

  /// Synced horizontal controllers for sticky header + body on narrow widths.
  final _headerHScroll = ScrollController();
  final _bodyHScroll = ScrollController();
  bool _hSyncing = false;

  static const _gold = Color(0xFFC5A059);
  static const _bgDark = Color(0xFF1E1B18);
  static const _denyRed = Color(0xFFEF4444);
  static const _minMatrixWidth = 748.0;
  static const _stickyHeaderExtent = 48.0;

  @override
  void initState() {
    super.initState();
    _headerHScroll.addListener(_syncBodyFromHeader);
    _bodyHScroll.addListener(_syncHeaderFromBody);
    _expandDefaults();
  }

  void _syncBodyFromHeader() {
    if (_hSyncing || !_bodyHScroll.hasClients) return;
    _hSyncing = true;
    _bodyHScroll.jumpTo(
      _headerHScroll.offset.clamp(0.0, _bodyHScroll.position.maxScrollExtent),
    );
    _hSyncing = false;
  }

  void _syncHeaderFromBody() {
    if (_hSyncing || !_headerHScroll.hasClients) return;
    _hSyncing = true;
    _headerHScroll.jumpTo(
      _bodyHScroll.offset.clamp(0.0, _headerHScroll.position.maxScrollExtent),
    );
    _hSyncing = false;
  }

  @override
  void didUpdateWidget(covariant PermissionMatrixPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalog != widget.catalog) {
      _expandDefaults();
    }
  }

  void _expandDefaults() {
    PermissionCatalogCategory? cat;
    for (final c in widget.catalog.categories) {
      if (c.category.toUpperCase() == _suite) {
        cat = c;
        break;
      }
    }
    if (cat == null) return;
    setState(() {
      _expanded
        ..clear()
        ..addAll(cat!.modules.map((m) => m.key));
    });
  }

  @override
  void dispose() {
    _headerHScroll.removeListener(_syncBodyFromHeader);
    _bodyHScroll.removeListener(_syncHeaderFromBody);
    _headerHScroll.dispose();
    _bodyHScroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  PermissionCatalogCategory? get _activeCategory {
    for (final c in widget.catalog.categories) {
      if (c.category.toUpperCase() == _suite) return c;
    }
    return null;
  }

  List<PermissionCatalogNode> get _filteredRoots {
    final cat = _activeCategory;
    if (cat == null) return const [];
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return cat.modules;

    bool matches(PermissionCatalogNode n) {
      if (n.name.toLowerCase().contains(q) ||
          n.key.toLowerCase().contains(q)) {
        return true;
      }
      return n.children.any(matches);
    }

    PermissionCatalogNode prune(PermissionCatalogNode n) {
      final kids = n.children.where(matches).map(prune).toList();
      return PermissionCatalogNode(
        key: n.key,
        name: n.name,
        description: n.description,
        category: n.category,
        parentKey: n.parentKey,
        isFeature: n.isFeature,
        sortOrder: n.sortOrder,
        children: kids,
      );
    }

    return cat.modules.where(matches).map(prune).toList();
  }

  ModulePermission _rolePerm(String key) {
    return widget.roleFlags?[key] ?? ModulePermission.empty(key, category: _suite);
  }

  bool _roleBaselineHas(String moduleKey, String action) {
    return widget.roleBaseline?[moduleKey]?.contains(action) ?? false;
  }

  PermissionOverrideEffect _effect(String moduleKey, String effectKey) {
    return widget.overridesByKey?[moduleKey]?.effectFor(effectKey) ??
        PermissionOverrideEffect.inherit;
  }

  Future<void> _runBusy(String track, Future<void> Function() fn) async {
    if (_busy.contains(track) || widget.readOnly) return;
    if (widget.readOnlyMessage != null && widget.readOnly) {
      _toast(widget.readOnlyMessage!);
      return;
    }
    setState(() => _busy.add(track));
    try {
      await fn();
    } finally {
      if (mounted) setState(() => _busy.remove(track));
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _onRoleToggle(
    String moduleKey,
    String flagKey,
    bool next,
  ) async {
    if (widget.readOnly) {
      if (widget.readOnlyMessage != null) _toast(widget.readOnlyMessage!);
      return;
    }
    final current = _rolePerm(moduleKey);
    final patch = <String, dynamic>{flagKey: next};

    if (flagKey == 'canRead' && !next) {
      for (final c in PermissionActionColumn.columns) {
        patch[c.flagKey] = false;
      }
    } else if (flagKey != 'canRead' && next) {
      patch['canRead'] = true;
    } else if (flagKey == 'canRead' && next) {
      // keep other flags as-is
    } else {
      // turning off a non-read flag — fine
    }

    // Normalize: if any elevated action remains, ensure read stays on.
    final merged = {
      for (final c in PermissionActionColumn.columns)
        c.flagKey: patch.containsKey(c.flagKey)
            ? patch[c.flagKey] == true
            : current.flagFor(c.flagKey),
    };
    final anyElevated = PermissionActionColumn.columns
        .where((c) => c.flagKey != 'canRead')
        .any((c) => merged[c.flagKey] == true);
    if (anyElevated) patch['canRead'] = true;

    await _runBusy('$moduleKey-$flagKey', () async {
      await widget.onRolePatch?.call(moduleKey, patch);
    });
  }

  Future<void> _onRoleGrantAll(String moduleKey, bool enable) async {
    if (widget.readOnly) {
      if (widget.readOnlyMessage != null) _toast(widget.readOnlyMessage!);
      return;
    }
    final patch = {
      for (final c in PermissionActionColumn.columns) c.flagKey: enable,
    };
    await _runBusy('$moduleKey-all', () async {
      await widget.onRolePatch?.call(moduleKey, patch);
    });
  }

  Future<void> _onBulkNodeAction(
    PermissionCatalogNode node, {
    required bool includeChildren,
    required String action, // 'allow' | 'deny' | 'inherit'
  }) async {
    if (widget.readOnly) {
      if (widget.readOnlyMessage != null) _toast(widget.readOnlyMessage!);
      return;
    }
    final keys = <String>[
      node.key,
      if (includeChildren) ...node.children.map((c) => c.key),
    ];
    await _runBusy('${node.key}-bulk', () async {
      for (final k in keys) {
        if (widget.mode == PermissionMatrixMode.role) {
          final enable = action == 'allow';
          final patch = {
            for (final c in PermissionActionColumn.columns) c.flagKey: enable,
          };
          await widget.onRolePatch?.call(k, patch);
        } else {
          final eff = action == 'allow'
              ? 'ALLOW'
              : action == 'deny'
                  ? 'DENY'
                  : 'INHERIT';
          final patch = {
            for (final c in PermissionActionColumn.columns) c.effectKey: eff,
          };
          await widget.onEmployeePatch?.call(k, patch);
        }
      }
    });
  }

  Future<void> _onRoleScope(String moduleKey, EmployeeViewScope scope) async {
    if (widget.readOnly) return;
    await _runBusy('$moduleKey-scope', () async {
      await widget.onRolePatch?.call(moduleKey, {
        'employeeViewScope': employeeViewScopeToJson(scope),
        if (scope != EmployeeViewScope.none) 'canRead': true,
      });
    });
  }

  PermissionOverrideEffect _cycleEffect(PermissionOverrideEffect current) {
    switch (current) {
      case PermissionOverrideEffect.inherit:
        return PermissionOverrideEffect.allow;
      case PermissionOverrideEffect.allow:
        return PermissionOverrideEffect.deny;
      case PermissionOverrideEffect.deny:
        return PermissionOverrideEffect.inherit;
    }
  }

  Future<void> _onEmployeeCycle(
    String moduleKey,
    PermissionActionColumn col,
  ) async {
    if (widget.readOnly) {
      if (widget.readOnlyMessage != null) _toast(widget.readOnlyMessage!);
      return;
    }
    final next = _cycleEffect(_effect(moduleKey, col.effectKey));
    await _runBusy('$moduleKey-${col.effectKey}', () async {
      await widget.onEmployeePatch?.call(moduleKey, {
        col.effectKey: permissionOverrideEffectToJson(next),
      });
    });
  }

  Future<void> _onEmployeeScope(
    String moduleKey,
    EmployeeViewScope? scope,
  ) async {
    if (widget.readOnly) return;
    await _runBusy('$moduleKey-scope', () async {
      await widget.onEmployeePatch?.call(moduleKey, {
        'employeeViewScope':
            scope == null ? null : employeeViewScopeToJson(scope),
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final availableSuites = PermissionMatrixPanel.suiteTabs
        .where((s) => widget.catalog.categories
            .any((c) => c.category.toUpperCase() == s))
        .toList();
    if (availableSuites.isNotEmpty && !availableSuites.contains(_suite)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _suite = availableSuites.first;
          _expandDefaults();
        });
      });
    }

    final pad = widget.padding;
    final chrome = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.leading != null) ...[
          widget.leading!,
          const SizedBox(height: 16),
        ],
        _buildSuiteTabs(isDark, availableSuites),
        const SizedBox(height: 12),
        _buildToolbar(isDark),
        if (widget.mode == PermissionMatrixMode.employee) ...[
          const SizedBox(height: 10),
          _buildEmployeeLegend(isDark),
        ],
        if (widget.showScopeDropdown &&
            _suite == 'HRMS' &&
            _filteredRoots.any((n) => n.key == 'PERSONAL_INFO')) ...[
          const SizedBox(height: 12),
          _buildWorkforceVisibilityCard(isDark),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 4),
      ],
    );

    final roots = _filteredRoots;

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
          sliver: SliverToBoxAdapter(child: chrome),
        ),
        // Sticky Module / Feature + action columns while scrolling the list.
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, 0),
          sliver: SliverPersistentHeader(
            pinned: true,
            delegate: _StickyMatrixHeaderDelegate(
              extent: _stickyHeaderExtent,
              backgroundColor: isDark ? _bgDark : const Color(0xFFF0F4F8),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final needsHScroll = constraints.maxWidth < _minMatrixWidth;
                  final header = _buildHeaderRow(isDark);
                  if (!needsHScroll) return header;
                  return SingleChildScrollView(
                    controller: _headerHScroll,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: _minMatrixWidth,
                      child: header,
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(pad.left, 4, pad.right, pad.bottom),
          sliver: SliverToBoxAdapter(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final needsHScroll = constraints.maxWidth < _minMatrixWidth;
                final body = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...roots.map((root) => _buildParentBlock(root, isDark)),
                    if (roots.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Center(
                          child: Text(
                            _search.isEmpty
                                ? 'No modules in $_suite'
                                : 'No modules match "$_search"',
                            style: TextStyle(
                              color: isDark
                                  ? Colors.white38
                                  : const Color(0xFF607D8B),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
                if (!needsHScroll) return body;
                return SingleChildScrollView(
                  controller: _bodyHScroll,
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: _minMatrixWidth,
                    child: body,
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  void _showModuleInfo(PermissionCatalogNode node, bool isDark) {
    final desc = (node.description ?? '').trim();
    final body = desc.isNotEmpty
        ? desc
        : (node.isFeature
            ? 'Fine-grained feature under its parent module. Granting the parent '
                'during migration also unlocks this feature until you customize it.'
            : 'Top-level module. Child features inherit these flags when no '
                'explicit feature row exists yet, so existing access keeps working.');

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: isDark ? _bgDark : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            const Icon(Icons.info_outline_rounded, color: _gold, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                node.name,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                  color: isDark ? Colors.white : const Color(0xFF212F3D),
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: _gold.withValues(alpha: 0.35)),
              ),
              child: Text(
                node.key,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              body,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: isDark ? Colors.white70 : const Color(0xFF455A64),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              node.isFeature
                  ? 'Columns: Read / Write / Approve / Delete / Export / Assign / Config control what this feature can do for the selected role or employee.'
                  : 'Parent modules group features. Use Expand to tune each child independently; leave them inherited from the parent for seamless upgrades.',
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: isDark ? Colors.white38 : const Color(0xFF78909C),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text(
              'Got it',
              style: TextStyle(fontWeight: FontWeight.w700, color: _gold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuiteTabs(bool isDark, List<String> suites) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? _bgDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? _gold.withValues(alpha: 0.18) : const Color(0xFFCFD8DC),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxWidth < 520;
          return Row(
            children: suites.map((suite) {
              final selected = _suite == suite;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(9),
                  onTap: () {
                    setState(() {
                      _suite = suite;
                      _expandDefaults();
                    });
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: EdgeInsets.symmetric(
                      vertical: compact ? 10 : 12,
                      horizontal: 6,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? _gold.withValues(alpha: isDark ? 0.22 : 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(9),
                      border: selected
                          ? Border.all(color: _gold.withValues(alpha: 0.45))
                          : null,
                    ),
                    child: Text(
                      suite == 'COLLABORATION'
                          ? (compact ? 'Collab' : 'Collaboration')
                          : suite,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: compact ? 11 : 13,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                        color: selected
                            ? (isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818))
                            : (isDark ? Colors.white54 : const Color(0xFF607D8B)),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          );
        },
      ),
    );
  }

  Widget _buildToolbar(bool isDark) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            controller: _searchCtrl,
            onChanged: (v) => setState(() => _search = v),
            decoration: InputDecoration(
              hintText: 'Search modules…',
              hintStyle: TextStyle(
                color: isDark ? Colors.white30 : const Color(0xFF90A4AE),
              ),
              prefixIcon: const Icon(Icons.search_rounded, color: _gold, size: 20),
              isDense: true,
              filled: true,
              fillColor: isDark ? _bgDark : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? _gold.withValues(alpha: 0.18)
                      : const Color(0xFFCFD8DC),
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: isDark
                      ? _gold.withValues(alpha: 0.15)
                      : const Color(0xFFCFD8DC),
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: _gold, width: 1.5),
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            ),
            style: TextStyle(
              color: isDark ? Colors.white : const Color(0xFF212F3D),
              fontSize: 13,
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: 'Expand all',
          onPressed: () {
            final roots = _filteredRoots.map((e) => e.key);
            setState(() => _expanded.addAll(roots));
          },
          icon: Icon(
            Icons.unfold_more_rounded,
            color: isDark ? Colors.white70 : const Color(0xFF455A64),
          ),
        ),
        IconButton(
          tooltip: 'Collapse all',
          onPressed: () => setState(_expanded.clear),
          icon: Icon(
            Icons.unfold_less_rounded,
            color: isDark ? Colors.white70 : const Color(0xFF455A64),
          ),
        ),
      ],
    );
  }

  Widget _buildEmployeeLegend(bool isDark) {
    Widget chip(String label, Widget leading) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isDark ? _bgDark : const Color(0xFFF0F4F8),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isDark ? _gold.withValues(alpha: 0.12) : const Color(0xFFCFD8DC),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            leading,
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: isDark ? Colors.white70 : const Color(0xFF455A64),
              ),
            ),
          ],
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 6,
      children: [
        chip(
          'Inherit (role)',
          SizedBox(
            width: 18,
            height: 18,
            child: Checkbox(
              tristate: true,
              value: null,
              onChanged: null,
              fillColor: WidgetStateProperty.all(_gold.withValues(alpha: 0.35)),
            ),
          ),
        ),
        chip(
          'Allow',
          const SizedBox(
            width: 18,
            height: 18,
            child: Checkbox(
              value: true,
              onChanged: null,
              activeColor: _gold,
            ),
          ),
        ),
        chip(
          'Deny',
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(3),
              border: Border.all(color: _denyRed, width: 1.6),
            ),
            child: const Icon(Icons.close, size: 12, color: _denyRed),
          ),
        ),
        Text(
          'Tap cycles Inherit → Allow → Deny',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: isDark ? Colors.white38 : const Color(0xFF78909C),
          ),
        ),
      ],
    );
  }

  Widget _buildHeaderRow(bool isDark) {
    // Opaque fill so scrolled rows never bleed through the pinned header.
    return Container(
      height: _stickyHeaderExtent,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: isDark ? _bgDark : const Color(0xFFF0F4F8),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? _gold.withValues(alpha: 0.14) : const Color(0xFFCFD8DC),
        ),
      ),
      child: Row(
        children: [
          const Expanded(
            flex: 4,
            child: Text(
              'Module / Feature',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
                color: Color(0xFF90A4AE),
              ),
            ),
          ),
          ...PermissionActionColumn.columns.map(
            (c) => SizedBox(
              width: 56,
              child: Text(
                c.label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.2,
                  color: Color(0xFF90A4AE),
                ),
              ),
            ),
          ),
          const SizedBox(
            width: 68,
            child: Text(
              'All',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
                color: Color(0xFF90A4AE),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildParentBlock(PermissionCatalogNode root, bool isDark) {
    final expanded = _expanded.contains(root.key) || _search.trim().isNotEmpty;
    final hasKids = root.children.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? _bgDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? _gold.withValues(alpha: 0.14) : const Color(0xFFCFD8DC),
        ),
      ),
      child: Column(
        children: [
          _buildRow(
            node: root,
            isDark: isDark,
            indent: 0,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _rowBulkMenu(root, isDark),
                if (hasKids)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: () {
                      setState(() {
                        if (_expanded.contains(root.key)) {
                          _expanded.remove(root.key);
                        } else {
                          _expanded.add(root.key);
                        }
                      });
                    },
                    icon: Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      color: isDark ? _gold : const Color(0xFF607D8B),
                    ),
                  ),
              ],
            ),
          ),
          if (expanded && hasKids)
            ...root.children.map(
              (child) => _buildRow(
                node: child,
                isDark: isDark,
                indent: 1,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (widget.mode == PermissionMatrixMode.role)
                      _roleAllCheckbox(child.key),
                    _rowBulkMenu(child, isDark),
                  ],
                ),
                isFeature: true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildRow({
    required PermissionCatalogNode node,
    required bool isDark,
    required int indent,
    required Widget trailing,
    bool isFeature = false,
  }) {
    return Container(
      padding: EdgeInsets.fromLTRB(10.0 + indent * 16, 6, 6, 6),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: isDark
                ? Colors.white.withValues(alpha: 0.04)
                : const Color(0xFFECEFF1),
          ),
        ),
        color: isFeature
            ? (isDark
                ? Colors.white.withValues(alpha: 0.02)
                : const Color(0xFFF8FAFC))
            : null,
      ),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Row(
              children: [
                if (isFeature)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.subdirectory_arrow_right_rounded,
                      size: 16,
                      color: isDark ? Colors.white24 : const Color(0xFFB0BEC5),
                    ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              node.name,
                              style: TextStyle(
                                fontSize: isFeature ? 12.5 : 13.5,
                                fontWeight:
                                    isFeature ? FontWeight.w600 : FontWeight.w800,
                                color: isDark
                                    ? Colors.white
                                    : const Color(0xFF212F3D),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Explain ${node.name}',
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 28,
                              minHeight: 28,
                            ),
                            icon: Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: isDark
                                  ? Colors.white38
                                  : const Color(0xFF90A4AE),
                            ),
                            onPressed: () => _showModuleInfo(node, isDark),
                          ),
                        ],
                      ),
                      if (node.description != null &&
                          node.description!.isNotEmpty)
                        Text(
                          node.description!,
                          maxLines: isFeature ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? Colors.white38
                                : const Color(0xFF78909C),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ...PermissionActionColumn.columns.map((col) {
            return SizedBox(
              width: 56,
              child: Center(child: _buildActionControl(node.key, col)),
            );
          }),
          SizedBox(
            width: 68,
            child: Center(child: trailing),
          ),
        ],
      ),
    );
  }

  Widget _rowBulkMenu(PermissionCatalogNode node, bool isDark) {
    final busy = _busy.contains('${node.key}-bulk');
    if (busy) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: _gold),
      );
    }
    final hasKids = node.children.isNotEmpty;
    return PopupMenuButton<String>(
      tooltip: 'Allow / Deny all',
      padding: EdgeInsets.zero,
      iconSize: 18,
      icon: Icon(
        Icons.checklist_rounded,
        size: 18,
        color: isDark ? _gold : const Color(0xFF455A64),
      ),
      onSelected: (val) {
        switch (val) {
          case 'allow_self':
            _onBulkNodeAction(node, includeChildren: false, action: 'allow');
            break;
          case 'deny_self':
            _onBulkNodeAction(node, includeChildren: false, action: 'deny');
            break;
          case 'inherit_self':
            _onBulkNodeAction(node, includeChildren: false, action: 'inherit');
            break;
          case 'allow_all':
            _onBulkNodeAction(node, includeChildren: true, action: 'allow');
            break;
          case 'deny_all':
            _onBulkNodeAction(node, includeChildren: true, action: 'deny');
            break;
          case 'inherit_all':
            _onBulkNodeAction(node, includeChildren: true, action: 'inherit');
            break;
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'allow_self',
          child: Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 17, color: Color(0xFF10B981)),
              SizedBox(width: 8),
              Text('Allow all (this row)'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'deny_self',
          child: Row(
            children: [
              Icon(Icons.cancel_outlined, size: 17, color: _denyRed),
              SizedBox(width: 8),
              Text('Deny all (this row)'),
            ],
          ),
        ),
        if (widget.mode == PermissionMatrixMode.employee)
          const PopupMenuItem(
            value: 'inherit_self',
            child: Row(
              children: [
                Icon(Icons.restart_alt_rounded, size: 17, color: _gold),
                SizedBox(width: 8),
                Text('Inherit all (this row)'),
              ],
            ),
          ),
        if (hasKids) ...[
          const PopupMenuDivider(),
          const PopupMenuItem(
            value: 'allow_all',
            child: Row(
              children: [
                Icon(Icons.done_all_rounded, size: 17, color: Color(0xFF10B981)),
                SizedBox(width: 8),
                Text('Allow module + submodules'),
              ],
            ),
          ),
          const PopupMenuItem(
            value: 'deny_all',
            child: Row(
              children: [
                Icon(Icons.block_rounded, size: 17, color: _denyRed),
                SizedBox(width: 8),
                Text('Deny module + submodules'),
              ],
            ),
          ),
          if (widget.mode == PermissionMatrixMode.employee)
            const PopupMenuItem(
              value: 'inherit_all',
              child: Row(
                children: [
                  Icon(Icons.restore_rounded, size: 17, color: _gold),
                  SizedBox(width: 8),
                  Text('Inherit module + submodules'),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _roleAllCheckbox(String moduleKey) {
    if (widget.mode != PermissionMatrixMode.role) {
      return const SizedBox.shrink();
    }
    final perm = _rolePerm(moduleKey);
    final busy = _busy.any((k) => k.startsWith('$moduleKey-'));
    if (busy) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: _gold),
      );
    }
    return Tooltip(
      message: 'Grant / revoke all',
      child: Checkbox(
        value: perm.hasAll
            ? true
            : (perm.hasAny ? null : false),
        tristate: true,
        activeColor: _gold,
        onChanged: widget.readOnly
            ? null
            : (v) {
                final enable = v == true || v == null && !perm.hasAll;
                _onRoleGrantAll(moduleKey, enable);
              },
      ),
    );
  }

  Widget _buildActionControl(String moduleKey, PermissionActionColumn col) {
    final busy = _busy.contains('$moduleKey-${col.flagKey}') ||
        _busy.contains('$moduleKey-${col.effectKey}');
    if (busy) {
      return const SizedBox(
        width: 16,
        height: 16,
        child: CircularProgressIndicator(strokeWidth: 2, color: _gold),
      );
    }

    if (widget.mode == PermissionMatrixMode.role) {
      final granted = widget.readOnly
          ? true // superadmin display: show all granted if readOnlyMessage set
          : _rolePerm(moduleKey).flagFor(col.flagKey);
      final displayGranted = widget.readOnly && widget.readOnlyMessage != null
          ? true
          : granted;
      return Checkbox(
        value: displayGranted,
        activeColor: _gold,
        onChanged: widget.readOnly
            ? (_) {
                if (widget.readOnlyMessage != null) {
                  _toast(widget.readOnlyMessage!);
                }
              }
            : (v) => _onRoleToggle(moduleKey, col.flagKey, v == true),
      );
    }

    // Employee tri-state
    final effect = _effect(moduleKey, col.effectKey);
    final roleHas = _roleBaselineHas(moduleKey, col.action);
    return Tooltip(
      message: _employeeTooltip(effect, roleHas),
      child: _TriStatePermissionCheckbox(
        effect: effect,
        roleGranted: roleHas,
        onTap: () => _onEmployeeCycle(moduleKey, col),
      ),
    );
  }

  String _employeeTooltip(PermissionOverrideEffect effect, bool roleHas) {
    final roleHint = roleHas ? 'Role: granted' : 'Role: denied';
    switch (effect) {
      case PermissionOverrideEffect.inherit:
        return 'Inherit · $roleHint';
      case PermissionOverrideEffect.allow:
        return 'Override: Allow · $roleHint';
      case PermissionOverrideEffect.deny:
        return 'Override: Deny · $roleHint';
    }
  }

  Widget _buildWorkforceVisibilityCard(bool isDark) {
    const moduleKey = 'PERSONAL_INFO';
    final options = <({String key, String title, String subtitle, EmployeeViewScope? scope})>[
      (
        key: 'NONE',
        title: 'No directory',
        subtitle: 'Cannot browse workforce list',
        scope: EmployeeViewScope.none,
      ),
      (
        key: 'SELF',
        title: 'Own profile only',
        subtitle: 'Can open own employee record',
        scope: EmployeeViewScope.self,
      ),
      (
        key: 'INSTITUTE',
        title: 'Institute',
        subtitle: 'See colleagues in same institute',
        scope: EmployeeViewScope.institute,
      ),
      (
        key: 'UNIVERSITY',
        title: 'Organization-wide',
        subtitle: 'See the full workforce directory',
        scope: EmployeeViewScope.university,
      ),
    ];

    String selectedKey;
    if (widget.mode == PermissionMatrixMode.role) {
      selectedKey = employeeViewScopeToJson(_rolePerm(moduleKey).employeeViewScope);
    } else {
      final override = widget.overridesByKey?[moduleKey]?.employeeViewScope;
      selectedKey = override == null
          ? 'INHERIT'
          : employeeViewScopeToJson(override);
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? _bgDark : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? _gold.withValues(alpha: 0.22) : const Color(0xFFCFD8DC),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.groups_rounded,
                size: 18,
                color: isDark ? _gold : const Color(0xFF455A64),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Workforce visibility',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                    color: isDark ? Colors.white : const Color(0xFF212F3D),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Controls who this ${widget.mode == PermissionMatrixMode.role ? 'role' : 'employee'} can see in Workforce. '
            'This is not a module toggle.',
            style: TextStyle(
              fontSize: 12,
              height: 1.35,
              color: isDark ? Colors.white54 : const Color(0xFF607D8B),
            ),
          ),
          if (widget.mode == PermissionMatrixMode.employee) ...[
            const SizedBox(height: 8),
            Text(
              'Role baseline: ${_scopeLabel(widget.roleScope ?? EmployeeViewScope.none)}'
              ' · Effective: ${_scopeLabel(widget.employeeViewScope ?? widget.roleScope ?? EmployeeViewScope.none)}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: isDark ? const Color(0xFFE2D6BE) : const Color(0xFF5C4818),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.mode == PermissionMatrixMode.employee)
                _scopeChoiceChip(
                  isDark: isDark,
                  selected: selectedKey == 'INHERIT',
                  title: 'Inherit role',
                  subtitle: _scopeLabel(widget.roleScope ?? EmployeeViewScope.none),
                  onTap: widget.readOnly
                      ? null
                      : () => _onEmployeeScope(moduleKey, null),
                ),
              ...options.map(
                (o) => _scopeChoiceChip(
                  isDark: isDark,
                  selected: selectedKey == o.key,
                  title: o.title,
                  subtitle: o.subtitle,
                  onTap: widget.readOnly
                      ? null
                      : () {
                          if (widget.mode == PermissionMatrixMode.role) {
                            _onRoleScope(moduleKey, o.scope!);
                          } else {
                            _onEmployeeScope(moduleKey, o.scope);
                          }
                        },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _scopeLabel(EmployeeViewScope scope) {
    switch (scope) {
      case EmployeeViewScope.self:
        return 'Own profile only';
      case EmployeeViewScope.institute:
        return 'Institute';
      case EmployeeViewScope.university:
        return 'Organization-wide';
      case EmployeeViewScope.none:
        return 'No directory';
    }
  }

  Widget _scopeChoiceChip({
    required bool isDark,
    required bool selected,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 168,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: selected
              ? _gold.withValues(alpha: isDark ? 0.22 : 0.14)
              : (isDark ? const Color(0xFF161310) : const Color(0xFFF8FAFC)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected
                ? _gold
                : (isDark ? _gold.withValues(alpha: 0.14) : const Color(0xFFCFD8DC)),
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: isDark ? Colors.white : const Color(0xFF212F3D),
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 11,
                height: 1.25,
                color: isDark ? Colors.white54 : const Color(0xFF607D8B),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StickyMatrixHeaderDelegate extends SliverPersistentHeaderDelegate {
  _StickyMatrixHeaderDelegate({
    required this.extent,
    required this.backgroundColor,
    required this.child,
  });

  final double extent;
  final Color backgroundColor;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Material(
      elevation: overlapsContent ? 3 : 0,
      shadowColor: Colors.black54,
      color: backgroundColor,
      child: SizedBox(height: extent, child: child),
    );
  }

  @override
  bool shouldRebuild(covariant _StickyMatrixHeaderDelegate oldDelegate) {
    return extent != oldDelegate.extent ||
        backgroundColor != oldDelegate.backgroundColor ||
        child != oldDelegate.child;
  }
}

class _TriStatePermissionCheckbox extends StatelessWidget {
  const _TriStatePermissionCheckbox({
    required this.effect,
    required this.roleGranted,
    required this.onTap,
  });

  final PermissionOverrideEffect effect;
  final bool roleGranted;
  final VoidCallback onTap;

  static const _gold = Color(0xFFC5A059);
  static const _denyRed = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context) {
    Widget box;
    switch (effect) {
      case PermissionOverrideEffect.inherit:
        box = SizedBox(
          width: 22,
          height: 22,
          child: Checkbox(
            tristate: true,
            value: null,
            onChanged: (_) => onTap(),
            fillColor: WidgetStateProperty.resolveWith((states) {
              return roleGranted
                  ? _gold.withValues(alpha: 0.45)
                  : Colors.grey.withValues(alpha: 0.35);
            }),
          ),
        );
        break;
      case PermissionOverrideEffect.allow:
        box = SizedBox(
          width: 22,
          height: 22,
          child: Checkbox(
            value: true,
            onChanged: (_) => onTap(),
            activeColor: _gold,
          ),
        );
        break;
      case PermissionOverrideEffect.deny:
        box = InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: _denyRed, width: 1.8),
              color: _denyRed.withValues(alpha: 0.08),
            ),
            child: const Icon(Icons.close, size: 14, color: _denyRed),
          ),
        );
        break;
    }
    return box;
  }
}
