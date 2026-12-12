import 'dart:async';

import 'package:flutter/material.dart';
import 'package:nb_crm_flutter/core/widgets/nb_searchable_dropdown.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../core/realtime/app_event_bus.dart';
import '../../../core/widgets/nb_form_layout.dart';
import '../data/lookup_repository.dart';
import '../domain/lookup_models.dart';
import 'quick_create_lookup_dialog.dart';

/// Resolves active lookup options for [category], with optional hardcoded fallbacks.
List<LookupOption> resolveLookupOptions(
  dynamic refOrContext,
  String category, {
  List<LookupOption> fallback = const [],
}) {
  if (refOrContext is BuildContext) {
    try {
      final cached = refOrContext.read<LookupRepository>().getCached(category);
      if (cached.isNotEmpty) return cached;
    } catch (_) {}
  }
  return fallback;
}

bool lookupsLoading([dynamic refOrContext, String? category]) => false;

void _defer(VoidCallback fn) {
  WidgetsBinding.instance.addPostFrameCallback((_) => fn());
}

class _LookupContextWrapper extends StatefulWidget {
  const _LookupContextWrapper({
    required this.category,
    required this.builder,
    this.fallback = const [],
    this.onQuickCreated,
    this.quickCreateSelectsLabel = false,
    this.enableQuickCreate = true,
    this.parentCategory,
    this.parentCode,
    this.parentLabel,
    this.quickCreateIconColor,
    this.constrainWidth = false,
    this.maxWidth = NbFormMetrics.dropdownMaxWidth,
  });

  final String category;
  final Widget Function(BuildContext context, List<LookupOption> options, bool isLoading) builder;
  final List<LookupOption> fallback;
  /// Called with option code (or label when [quickCreateSelectsLabel] is true).
  final ValueChanged<String>? onQuickCreated;
  final bool quickCreateSelectsLabel;
  final bool enableQuickCreate;
  final String? parentCategory;
  final String? parentCode;
  final String? parentLabel;
  final Color? quickCreateIconColor;
  /// When true, caps the dropdown (+ add) row so it doesn't stretch full width.
  final bool constrainWidth;
  final double maxWidth;

  @override
  State<_LookupContextWrapper> createState() => _LookupContextWrapperState();
}

class _LookupContextWrapperState extends State<_LookupContextWrapper> {
  List<LookupOption>? _options;
  bool _isLoading = false;
  bool _creating = false;
  StreamSubscription<ErpRealtimeEvent>? _busSub;

  bool get _showQuickCreate =>
      widget.enableQuickCreate && lookupQuickCreateAllowed(widget.category);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    _busSub = AppEventBus.instance.on<ErpRealtimeEvent>().listen((e) {
      if (e.module == 'lookups' || e.module == 'erp') {
        if (e.entityId == null ||
            e.entityId == widget.category ||
            e.entityId == 'all') {
          if (mounted) _load(force: true);
        }
      }
    });
  }

  @override
  void dispose() {
    _busSub?.cancel();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final repo = context.read<LookupRepository>();
    if (force) repo.invalidateCategory(widget.category);
    final cached = force ? const <LookupOption>[] : repo.getCached(widget.category);
    if (cached.isNotEmpty) {
      if (mounted) setState(() => _options = cached);
      return;
    }
    if (mounted) setState(() => _isLoading = true);
    try {
      final res = await repo.listByCategory(widget.category);
      if (mounted) {
        setState(() {
          _options = res.isNotEmpty ? res : widget.fallback;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _options = widget.fallback;
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _onAddPressed() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final created = await showQuickCreateLookupDialog(
        context,
        category: widget.category,
        parentCategory: widget.parentCategory,
        parentCode: widget.parentCode,
        parentLabel: widget.parentLabel,
      );
      if (!mounted || created == null) return;
      await _load(force: true);
      final selectValue =
          widget.quickCreateSelectsLabel ? created.label : created.code;
      widget.onQuickCreated?.call(selectValue);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.builder(context, _options ?? widget.fallback, _isLoading);
    Widget built = child;
    if (_showQuickCreate) {
      built = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: child),
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 6),
            child: IconButton(
              tooltip: 'Add new ${widget.category} option',
              onPressed: _creating ? null : _onAddPressed,
              icon: _creating
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      Icons.add_circle_outline,
                      color: widget.quickCreateIconColor,
                    ),
            ),
          ),
        ],
      );
    }
    if (!widget.constrainWidth) return built;
    return NbFormDropdownWidth(maxWidth: widget.maxWidth, child: built);
  }
}

/// Required dropdown bound to a lookup category (stores [LookupOption.code]).
Widget lookupDropdown({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required String? value,
  required ValueChanged<String> onChanged,
  List<LookupOption> fallback = const [],
  bool required = false,
  String? parentCategory,
  String? parentCode,
  String? parentLabel,
  InputDecoration? decoration,
  Color? dropdownColor,
  TextStyle? textStyle,
  Color? iconColor,
  bool showLabel = true,
  bool constrainWidth = true,
  double maxWidth = NbFormMetrics.dropdownMaxWidth,
}) {
  return _LookupContextWrapper(
    category: category,
    fallback: fallback,
    onQuickCreated: onChanged,
    parentCategory: parentCategory,
    parentCode: parentCode,
    parentLabel: parentLabel,
    quickCreateIconColor: iconColor,
    constrainWidth: constrainWidth,
    maxWidth: maxWidth,
    builder: (ctx, options, isLoading) {
      if (isLoading && options.isEmpty) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: InputDecorator(
            decoration: decoration ??
                InputDecoration(
                  labelText: showLabel ? (required ? '$label *' : label) : null,
                  border: const OutlineInputBorder(),
                ),
            child: const SizedBox(
              height: 24,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          ),
        );
      }
      return _LookupCodeDropdown(
        category: category,
        label: label,
        value: value,
        required: required,
        options: List<LookupOption>.from(options),
        onChanged: onChanged,
        decoration: decoration,
        dropdownColor: dropdownColor,
        textStyle: textStyle,
        iconColor: iconColor,
        showLabel: showLabel,
      );
    },
  );
}

/// Multi-select chips bound to a lookup category (stores codes as a set).
Widget lookupMultiCheckbox({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required Set<String> selected,
  required ValueChanged<Set<String>> onChanged,
  String? parentCategory,
  String? parentCode,
  String? parentLabel,
}) {
  return _LookupContextWrapper(
    category: category,
    parentCategory: parentCategory,
    parentCode: parentCode,
    parentLabel: parentLabel,
    onQuickCreated: (newCode) => onChanged(Set<String>.from(selected)..add(newCode)),
    builder: (ctx, options, isLoading) {
      if (isLoading && options.isEmpty) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
          child: const SizedBox(
            height: 24,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        );
      }
      if (options.isEmpty) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            helperText: 'Add options under Configurations → Projects → Amenities.',
          ),
          child: const Text('No amenities configured yet'),
        );
      }

      return _LookupMultiChipField(
        label: label,
        options: options,
        selected: selected,
        onChanged: onChanged,
      );
    },
  );
}

/// Multi-select checkbox field in an InputDecorator box (stores codes as a set).
Widget lookupCheckboxGroup({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required Set<String> selected,
  required ValueChanged<Set<String>> onChanged,
  bool required = false,
  String? errorText,
  String? parentCategory,
  String? parentCode,
  String? parentLabel,
}) {
  return _LookupContextWrapper(
    category: category,
    parentCategory: parentCategory,
    parentCode: parentCode,
    parentLabel: parentLabel,
    onQuickCreated: (newCode) => onChanged(Set<String>.from(selected)..add(newCode)),
    builder: (ctx, options, isLoading) {
      if (isLoading && options.isEmpty) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          child: const SizedBox(
            height: 28,
            child: Align(
              alignment: Alignment.centerLeft,
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        );
      }
      if (options.isEmpty) {
        return InputDecorator(
          decoration: InputDecoration(
            labelText: required ? '$label *' : label,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          ),
          child: const Text('No options configured', style: TextStyle(color: Colors.grey, fontSize: 13)),
        );
      }

      return _LookupCheckboxGroupField(
        label: label,
        options: options,
        selected: selected,
        onChanged: onChanged,
        required: required,
        errorText: errorText,
      );
    },
  );
}

class _LookupCheckboxGroupField extends StatelessWidget {
  const _LookupCheckboxGroupField({
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.required = false,
    this.errorText,
  });

  final String label;
  final List<LookupOption> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool required;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: required ? '$label *' : label,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        errorText: errorText,
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final o in options)
            InkWell(
              onTap: () {
                final next = Set<String>.from(selected);
                if (next.contains(o.code)) {
                  next.remove(o.code);
                } else {
                  next.add(o.code);
                }
                onChanged(next);
              },
              borderRadius: BorderRadius.circular(4),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: selected.contains(o.code),
                      onChanged: (bool? checked) {
                        final next = Set<String>.from(selected);
                        if (checked == true) {
                          next.add(o.code);
                        } else {
                          next.remove(o.code);
                        }
                        onChanged(next);
                      },
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      o.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: selected.contains(o.code) ? FontWeight.w600 : FontWeight.normal,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LookupMultiChipField extends StatelessWidget {
  const _LookupMultiChipField({
    required this.label,
    required this.options,
    required this.selected,
    required this.onChanged,
  });

  final String label;
  final List<LookupOption> options;
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    const accent = Color(0xFF2563eb);
    const accentDark = Color(0xFF1d4ed8);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: isDark ? Colors.white70 : const Color(0xFF607D8B),
              ),
            ),
            const Spacer(),
            if (selected.isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${selected.length} selected',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141210) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark
                  ? const Color(0xFFC5A059).withValues(alpha: 0.2)
                  : const Color(0xFFCFD8DC),
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final o in options)
                _AmenityChip(
                  label: o.label,
                  selected: selected.contains(o.code),
                  isDark: isDark,
                  accent: accent,
                  accentDark: accentDark,
                  onTap: () {
                    final next = Set<String>.from(selected);
                    if (next.contains(o.code)) {
                      next.remove(o.code);
                    } else {
                      next.add(o.code);
                    }
                    onChanged(next);
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AmenityChip extends StatelessWidget {
  const _AmenityChip({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.accent,
    required this.accentDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final Color accent;
  final Color accentDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? (isDark ? accentDark : accent)
        : (isDark ? const Color(0xFF1E1B18) : Colors.white);
    final border = selected
        ? (isDark ? accent : accent)
        : (isDark ? const Color(0xFF3A3530) : const Color(0xFFCFD8DC));
    final fg = selected
        ? Colors.white
        : (isDark ? Colors.white.withValues(alpha: 0.85) : const Color(0xFF37474F));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: border),
            boxShadow: selected && !isDark
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.18),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? Icons.check_circle_rounded : Icons.circle_outlined,
                size: 16,
                color: selected ? Colors.white : (isDark ? Colors.white38 : const Color(0xFF90A4AE)),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Nullable dropdown (includes "Not set").
Widget lookupNullableDropdown({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required String? value,
  required ValueChanged<String?> onChanged,
  List<LookupOption> fallback = const [],
  String? parentCategory,
  String? parentCode,
  String? parentLabel,
  bool constrainWidth = true,
  double maxWidth = NbFormMetrics.dropdownMaxWidth,
}) {
  if (context != null || ref == null) {
    return _LookupContextWrapper(
      category: category,
      fallback: fallback,
      parentCategory: parentCategory,
      parentCode: parentCode,
      parentLabel: parentLabel,
      onQuickCreated: (code) => onChanged(code),
      constrainWidth: constrainWidth,
      maxWidth: maxWidth,
      builder: (ctx, options, isLoading) {
        return _LookupNullableCodeDropdown(
          category: category,
          label: label,
          value: value,
          options: List<LookupOption>.from(options),
          onChanged: onChanged,
        );
      },
    );
  }
  final dropdown = _LookupNullableCodeDropdown(
    category: category,
    label: label,
    value: value,
    options: List<LookupOption>.from(
      resolveLookupOptions(ref, category, fallback: fallback),
    ),
    onChanged: onChanged,
  );
  if (!constrainWidth) return dropdown;
  return NbFormDropdownWidth(maxWidth: maxWidth, child: dropdown);
}

/// Dropdown that stores the **label** (for fields historically free-text like bank/org).
Widget lookupLabelDropdown({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required String? value,
  required ValueChanged<String> onChanged,
  List<String> fallbackLabels = const [],
  bool required = false,
  bool constrainWidth = true,
  double maxWidth = NbFormMetrics.dropdownMaxWidth,
}) {
  if (context != null || ref == null) {
    return _LookupContextWrapper(
      category: category,
      fallback: const [],
      quickCreateSelectsLabel: true,
      onQuickCreated: onChanged,
      constrainWidth: constrainWidth,
      maxWidth: maxWidth,
      builder: (ctx, options, isLoading) {
        final labels = List<String>.from(
          options.isNotEmpty ? options.map((o) => o.label) : fallbackLabels,
        );
        return _LookupLabelDropdown(
          category: category,
          label: label,
          value: value,
          required: required,
          labels: labels,
          options: options,
          onChanged: onChanged,
        );
      },
    );
  }
  final options = resolveLookupOptions(ref, category);
  final labels = List<String>.from(
    options.isNotEmpty ? options.map((o) => o.label) : fallbackLabels,
  );
  final dropdown = _LookupLabelDropdown(
    category: category,
    label: label,
    value: value,
    required: required,
    labels: labels,
    options: options,
    onChanged: onChanged,
  );
  if (!constrainWidth) return dropdown;
  return NbFormDropdownWidth(maxWidth: maxWidth, child: dropdown);
}

/// Nullable label dropdown (includes "Not set").
Widget lookupNullableLabelDropdown({
  dynamic ref,
  BuildContext? context,
  required String category,
  required String label,
  required String? value,
  required ValueChanged<String?> onChanged,
  List<String> fallbackLabels = const [],
  bool constrainWidth = true,
  double maxWidth = NbFormMetrics.dropdownMaxWidth,
}) {
  if (context != null || ref == null) {
    return _LookupContextWrapper(
      category: category,
      fallback: const [],
      quickCreateSelectsLabel: true,
      onQuickCreated: (label) => onChanged(label),
      constrainWidth: constrainWidth,
      maxWidth: maxWidth,
      builder: (ctx, options, isLoading) {
        final labels = List<String>.from(
          options.isNotEmpty ? options.map((o) => o.label) : fallbackLabels,
        );
        return _LookupNullableLabelDropdown(
          category: category,
          label: label,
          value: value,
          labels: labels,
          options: options,
          onChanged: onChanged,
        );
      },
    );
  }
  final options = resolveLookupOptions(ref, category);
  final labels = List<String>.from(
    options.isNotEmpty ? options.map((o) => o.label) : fallbackLabels,
  );
  final dropdown = _LookupNullableLabelDropdown(
    category: category,
    label: label,
    value: value,
    labels: labels,
    options: options,
    onChanged: onChanged,
  );
  if (!constrainWidth) return dropdown;
  return NbFormDropdownWidth(maxWidth: maxWidth, child: dropdown);
}

String? _matchCode(List<LookupOption> options, String? value) {
  if (value == null || value.isEmpty) return null;
  for (final o in options) {
    if (o.code == value || o.label == value) return o.code;
  }
  return value; // legacy free-text kept visible
}

String? _matchLabel(
  List<LookupOption> options,
  List<String> labels,
  String? value,
) {
  if (value == null || value.isEmpty) return null;
  if (labels.contains(value)) return value;
  for (final o in options) {
    if (o.code == value) return o.label;
  }
  return value; // legacy free-text kept visible
}

class _LookupCodeDropdown extends StatefulWidget {
  final String category;
  final String label;
  final String? value;
  final bool required;
  final List<LookupOption> options;
  final ValueChanged<String> onChanged;
  final InputDecoration? decoration;
  final Color? dropdownColor;
  final TextStyle? textStyle;
  final Color? iconColor;
  final bool showLabel;

  const _LookupCodeDropdown({
    required this.category,
    required this.label,
    required this.value,
    required this.required,
    required this.options,
    required this.onChanged,
    this.decoration,
    this.dropdownColor,
    this.textStyle,
    this.iconColor,
    this.showLabel = true,
  });

  @override
  State<_LookupCodeDropdown> createState() => _LookupCodeDropdownState();
}

class _LookupCodeDropdownState extends State<_LookupCodeDropdown> {
  String? _selected;

  @override
  void initState() {
    super.initState();
    _syncFromWidget(notifyParentIfDefaulted: true);
  }

  @override
  void didUpdateWidget(covariant _LookupCodeDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.options.length != widget.options.length) {
      // Options often arrive after first frame (async lookups). If we only
      // default visually and skip onChanged, required forms keep a null value.
      final optionsJustLoaded =
          oldWidget.options.isEmpty && widget.options.isNotEmpty;
      final parentStillEmpty = widget.value == null || widget.value!.isEmpty;
      _syncFromWidget(
        notifyParentIfDefaulted: optionsJustLoaded && parentStillEmpty,
      );
    }
  }

  void _syncFromWidget({required bool notifyParentIfDefaulted}) {
    final options = List<LookupOption>.from(widget.options);
    if (options.isEmpty) {
      _selected = null;
      return;
    }

    var matched = _matchCode(options, widget.value);
    if (matched != null && !options.any((o) => o.code == matched)) {
      options.insert(
        0,
        LookupOption(
          id: 'legacy',
          category: widget.category,
          code: matched,
          label: matched,
        ),
      );
    }

    if (matched == null && widget.required) {
      matched = options.first.code;
      // Always push required default into parent so form state matches UI.
      if (widget.value != matched) {
        _defer(() {
          if (mounted) widget.onChanged(matched!);
        });
      }
    }
    _selected = matched;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final options = List<LookupOption>.from(widget.options);
    if (options.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: InputDecorator(
          decoration: (widget.decoration ??
                  InputDecoration(
                    labelText: widget.showLabel ? widget.label : null,
                    border: const OutlineInputBorder(),
                  ))
              .copyWith(
            errorText:
                'No options configured. Add some under Configurations → ${widget.category}.',
          ),
          child: const Text('—'),
        ),
      );
    }

    var selected = _selected;
    if (selected != null && !options.any((o) => o.code == selected)) {
      options.insert(
        0,
        LookupOption(
          id: 'legacy',
          category: widget.category,
          code: selected,
          label: selected,
        ),
      );
    }
    if (selected == null && widget.required) {
      selected = options.first.code;
    }

    final effectiveTextStyle = widget.textStyle ??
        TextStyle(
          color: isDark ? Colors.white : const Color(0xFF0F172A),
          fontSize: 14,
        );
    final effectiveDropdownColor = widget.dropdownColor ??
        (isDark ? const Color(0xFF262626) : Colors.white);

    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: NbDropdownButtonFormField<String>(
        key: ValueKey('lookup-code-${widget.category}-$selected'),
        isExpanded: true,
        initialValue: selected,
        dropdownColor: effectiveDropdownColor,
        iconEnabledColor: widget.iconColor,
        style: effectiveTextStyle,
        decoration: widget.decoration ??
            InputDecoration(
              labelText: widget.showLabel
                  ? (widget.required ? '${widget.label} *' : widget.label)
                  : null,
              border: const OutlineInputBorder(),
            ),
        items: [
          for (final o in options)
            DropdownMenuItem(
              value: o.code,
              child: Text(
                o.label,
                overflow: TextOverflow.ellipsis,
                style: effectiveTextStyle,
              ),
            ),
        ],
        onChanged: (v) {
          if (v == null) return;
          setState(() => _selected = v);
          _defer(() => widget.onChanged(v));
        },
        validator: widget.required
            ? (v) => (v == null || v.isEmpty) ? '${widget.label} is required' : null
            : null,
      ),
    );
  }
}

class _LookupNullableCodeDropdown extends StatefulWidget {
  final String category;
  final String label;
  final String? value;
  final List<LookupOption> options;
  final ValueChanged<String?> onChanged;

  const _LookupNullableCodeDropdown({
    required this.category,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_LookupNullableCodeDropdown> createState() =>
      _LookupNullableCodeDropdownState();
}

class _LookupNullableCodeDropdownState
    extends State<_LookupNullableCodeDropdown> {
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = _matchCode(widget.options, widget.value);
  }

  @override
  void didUpdateWidget(covariant _LookupNullableCodeDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _selected = _matchCode(widget.options, widget.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = List<LookupOption>.from(widget.options);
    final selected = _selected;
    if (selected != null &&
        selected.isNotEmpty &&
        !options.any((o) => o.code == selected)) {
      options.insert(
        0,
        LookupOption(
          id: 'legacy',
          category: widget.category,
          code: selected,
          label: selected,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: NbDropdownButtonFormField<String?>(
        key: ValueKey('lookup-nullable-code-${widget.category}-$selected'),
        isExpanded: true,
        initialValue: selected,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('Not set')),
          for (final o in options)
            DropdownMenuItem<String?>(
              value: o.code,
              child: Text(o.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          setState(() => _selected = v);
          _defer(() => widget.onChanged(v));
        },
      ),
    );
  }
}

class _LookupLabelDropdown extends StatefulWidget {
  final String category;
  final String label;
  final String? value;
  final bool required;
  final List<String> labels;
  final List<LookupOption> options;
  final ValueChanged<String> onChanged;

  const _LookupLabelDropdown({
    required this.category,
    required this.label,
    required this.value,
    required this.required,
    required this.labels,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_LookupLabelDropdown> createState() => _LookupLabelDropdownState();
}

class _LookupLabelDropdownState extends State<_LookupLabelDropdown> {
  String? _selected;

  @override
  void initState() {
    super.initState();
    _syncFromWidget(notifyParentIfDefaulted: true);
  }

  @override
  void didUpdateWidget(covariant _LookupLabelDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value ||
        oldWidget.labels.length != widget.labels.length) {
      _syncFromWidget(notifyParentIfDefaulted: false);
    }
  }

  void _syncFromWidget({required bool notifyParentIfDefaulted}) {
    final labels = List<String>.from(widget.labels);
    if (labels.isEmpty) {
      _selected = null;
      return;
    }
    var matched = _matchLabel(widget.options, labels, widget.value);
    if (matched != null && !labels.contains(matched)) {
      labels.insert(0, matched);
    }
    if (matched == null && widget.required) {
      matched = labels.first;
      if (notifyParentIfDefaulted && widget.value != matched) {
        _defer(() {
          if (mounted) widget.onChanged(matched!);
        });
      }
    }
    _selected = matched;
  }

  @override
  Widget build(BuildContext context) {
    final labels = List<String>.from(widget.labels);
    if (labels.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: widget.label,
            border: const OutlineInputBorder(),
            errorText:
                'No options configured under Configurations → ${widget.category}.',
          ),
          child: const Text('—'),
        ),
      );
    }

    var selected = _selected;
    if (selected != null && !labels.contains(selected)) {
      labels.insert(0, selected);
    }
    if (selected == null && widget.required) {
      selected = labels.first;
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: NbDropdownButtonFormField<String>(
        key: ValueKey('lookup-label-${widget.category}-$selected'),
        initialValue: selected,
        decoration: InputDecoration(
          labelText: widget.required ? '${widget.label} *' : widget.label,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final l in labels) DropdownMenuItem(value: l, child: Text(l)),
        ],
        onChanged: (v) {
          if (v == null) return;
          setState(() => _selected = v);
          _defer(() => widget.onChanged(v));
        },
        validator: widget.required
            ? (v) => (v == null || v.isEmpty) ? '${widget.label} is required' : null
            : null,
      ),
    );
  }
}

class _LookupNullableLabelDropdown extends StatefulWidget {
  final String category;
  final String label;
  final String? value;
  final List<String> labels;
  final List<LookupOption> options;
  final ValueChanged<String?> onChanged;

  const _LookupNullableLabelDropdown({
    required this.category,
    required this.label,
    required this.value,
    required this.labels,
    required this.options,
    required this.onChanged,
  });

  @override
  State<_LookupNullableLabelDropdown> createState() =>
      _LookupNullableLabelDropdownState();
}

class _LookupNullableLabelDropdownState
    extends State<_LookupNullableLabelDropdown> {
  String? _selected;

  @override
  void initState() {
    super.initState();
    _selected = _matchLabel(widget.options, widget.labels, widget.value);
  }

  @override
  void didUpdateWidget(covariant _LookupNullableLabelDropdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      _selected = _matchLabel(widget.options, widget.labels, widget.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final labels = List<String>.from(widget.labels);
    final selected = _selected;
    if (selected != null &&
        selected.isNotEmpty &&
        !labels.contains(selected)) {
      labels.insert(0, selected);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 0),
      child: NbDropdownButtonFormField<String?>(
        key: ValueKey('lookup-nullable-label-${widget.category}-$selected'),
        initialValue: selected,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('Not set')),
          for (final l in labels)
            DropdownMenuItem<String?>(value: l, child: Text(l)),
        ],
        onChanged: (v) {
          setState(() => _selected = v);
          _defer(() => widget.onChanged(v));
        },
      ),
    );
  }
}
