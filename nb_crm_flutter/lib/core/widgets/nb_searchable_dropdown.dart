import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../keyboard/keyboard_nav_host.dart';
import '../theme/app_breakpoints.dart';
import 'nb_form_layout.dart';

/// Item count above which dropdowns open a searchable picker instead of the
/// native menu. Shared across [NbSearchableDropdown], [NbDropdownButtonFormField],
/// and [NbDropdownButton].
const int kNbDropdownSearchThreshold = 10;

/// Result of [showNbSearchablePicker]. `null` means the user dismissed.
class NbSearchablePickerSelection<T> {
  const NbSearchablePickerSelection.value(this.value) : cleared = false;
  const NbSearchablePickerSelection.cleared() : value = null, cleared = true;

  final T? value;
  final bool cleared;
}

/// Best-effort plain-text label from a [DropdownMenuItem] child tree.
String nbDropdownItemLabel(Widget? child) {
  if (child == null) return '';
  if (child is Text) return child.data ?? '';
  if (child is RichText) return child.text.toPlainText();
  if (child is Icon || child is Image) return '';

  if (child is Padding) return nbDropdownItemLabel(child.child);
  if (child is Center) return nbDropdownItemLabel(child.child);
  if (child is Align) return nbDropdownItemLabel(child.child);
  if (child is ColoredBox) return nbDropdownItemLabel(child.child);
  if (child is DecoratedBox) return nbDropdownItemLabel(child.child);
  if (child is DefaultTextStyle) return nbDropdownItemLabel(child.child);
  if (child is ExcludeSemantics) return nbDropdownItemLabel(child.child);
  if (child is Semantics) return nbDropdownItemLabel(child.child);
  if (child is Tooltip) return nbDropdownItemLabel(child.child);
  if (child is InkWell) return nbDropdownItemLabel(child.child);
  if (child is GestureDetector) return nbDropdownItemLabel(child.child);
  if (child is SingleChildScrollView) {
    return nbDropdownItemLabel(child.child);
  }
  if (child is Flexible) return nbDropdownItemLabel(child.child);
  if (child is Expanded) return nbDropdownItemLabel(child.child);
  if (child is SizedBox) return nbDropdownItemLabel(child.child);

  final List<Widget>? children = switch (child) {
    Row(:final children) => children,
    Column(:final children) => children,
    Wrap(:final children) => children,
    Flex(:final children) => children,
    _ => null,
  };
  if (children == null || children.isEmpty) return '';
  final parts = <String>[];
  for (final c in children) {
    final t = nbDropdownItemLabel(c).trim();
    if (t.isNotEmpty) parts.add(t);
  }
  return parts.join(' ');
}

/// Opens the shared responsive searchable picker.
///
/// Phone: bottom sheet. Tablet/desktop: centered dialog-style sheet.
/// Honors keyboard insets and clamps height so forms never overflow.
Future<NbSearchablePickerSelection<T>?> showNbSearchablePicker<T>({
  required BuildContext context,
  required String title,
  required List<T> items,
  required String Function(T item) itemLabel,
  String Function(T item)? itemSubtitle,
  dynamic Function(T item)? itemValue,
  T? selected,
  bool isDark = false,
  bool allowClear = false,
  String clearLabel = 'None',
}) {
  final width = MediaQuery.sizeOf(context).width;
  final useBottomSheet = width < AppBreakpoints.phone;

  Widget builder(BuildContext ctx) => _SearchablePickerSheet<T>(
    title: title,
    items: items,
    itemLabel: itemLabel,
    itemSubtitle: itemSubtitle,
    itemValue: itemValue,
    selected: selected,
    isDark: isDark,
    allowClear: allowClear,
    clearLabel: clearLabel,
    asBottomSheet: useBottomSheet,
  );

  if (useBottomSheet) {
    return showModalBottomSheet<NbSearchablePickerSelection<T>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: false,
      backgroundColor: Colors.transparent,
      builder: builder,
    );
  }

  return showDialog<NbSearchablePickerSelection<T>>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: width >= AppBreakpoints.desktop ? 80 : 24,
        vertical: 24,
      ),
      child: builder(ctx),
    ),
  );
}

/// An adaptive, searchable dropdown field (items + label API).
///
/// Rules:
/// - If [items] count is <= [searchThreshold] (default [kNbDropdownSearchThreshold]):
///   displays as a standard dropdown.
/// - If [items] count is > [searchThreshold]: opens an interactive searchable picker.
/// - If [filterSuperadmin] is true (default): removes items whose label contains
///   'superadmin'.
class NbSearchableDropdown<T> extends StatelessWidget {
  const NbSearchableDropdown({
    super.key,
    required this.items,
    required this.itemLabel,
    this.value,
    this.onChanged,
    this.itemSubtitle,
    this.itemValue,
    this.searchThreshold = kNbDropdownSearchThreshold,
    this.filterSuperadmin = true,
    this.hint,
    this.label,
    this.prefixIcon,
    this.decoration,
    this.dropdownColor,
    this.enabled = true,
    this.validator,
    this.constrainWidth = true,
    this.maxWidth = NbFormMetrics.searchableMaxWidth,
    this.allowClear = false,
    this.clearLabel = 'None',
  });

  final List<T> items;
  final String Function(T item) itemLabel;
  final String Function(T item)? itemSubtitle;
  final dynamic Function(T item)? itemValue;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final int searchThreshold;
  final bool filterSuperadmin;
  final String? hint;
  final String? label;
  final IconData? prefixIcon;
  final InputDecoration? decoration;
  final Color? dropdownColor;
  final bool enabled;
  final FormFieldValidator<T>? validator;
  final bool constrainWidth;
  final double maxWidth;
  final bool allowClear;
  final String clearLabel;

  List<T> get _sanitizedItems {
    if (!filterSuperadmin) return items;
    return items.where((item) {
      final text = itemLabel(item).toLowerCase();
      if (text.contains('superadmin')) return false;
      if (item.toString().toLowerCase().contains('superadmin')) return false;
      return true;
    }).toList();
  }

  bool _isItemEqual(T a, T b) {
    if (itemValue != null) {
      return itemValue!(a) == itemValue!(b);
    }
    return a == b;
  }

  T? _findMatchingValue(List<T> sanitized) {
    if (value == null) return null;
    for (final it in sanitized) {
      if (_isItemEqual(it, value as T)) return it;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final sanitized = _sanitizedItems;
    final matchedValue = _findMatchingValue(sanitized);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final defaultDeco = InputDecoration(
      labelText: label,
      hintText: hint ?? 'Select option...',
      prefixIcon: prefixIcon != null ? Icon(prefixIcon, size: 20) : null,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    );

    final effectiveDeco = (decoration ?? defaultDeco).copyWith(
      labelText: label ?? decoration?.labelText,
      hintText: hint ?? decoration?.hintText,
      prefixIcon:
          decoration?.prefixIcon ??
          (prefixIcon != null ? Icon(prefixIcon, size: 20) : null),
    );

    final effectiveFill = effectiveDeco.fillColor;
    final effectiveIsDark = effectiveFill != null
        ? ThemeData.estimateBrightnessForColor(effectiveFill) == Brightness.dark
        : isDark;
    final primaryTextColor = effectiveIsDark
        ? Colors.white
        : const Color(0xFF0F172A);
    final mutedIconColor = effectiveIsDark
        ? Colors.white70
        : const Color(0xFF475569);
    final hintTextColor =
        effectiveDeco.hintStyle?.color ??
        (effectiveIsDark ? Colors.white60 : const Color(0xFF64748B));

    if (sanitized.length <= searchThreshold) {
      final dropdown = DropdownButtonFormField<T>(
        initialValue: matchedValue,
        isExpanded: true,
        style: TextStyle(color: primaryTextColor, fontSize: 13.5),
        items: sanitized.map((item) {
          return DropdownMenuItem<T>(
            value: item,
            child: Text(
              itemLabel(item),
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: primaryTextColor, fontSize: 13.5),
            ),
          );
        }).toList(),
        onChanged: enabled ? onChanged : null,
        decoration: effectiveDeco,
        dropdownColor:
            dropdownColor ??
            (effectiveIsDark ? const Color(0xFF1E1E1E) : Colors.white),
        icon: Icon(Icons.keyboard_arrow_down_rounded, color: mutedIconColor),
        validator: validator,
      );
      final wrapped = NbKeyboardDropdownMarker(child: dropdown);
      if (!constrainWidth) return wrapped;
      return NbFormDropdownWidth(maxWidth: maxWidth, child: wrapped);
    }

    final selectedText = matchedValue != null ? itemLabel(matchedValue) : '';
    final hasSelection = selectedText.isNotEmpty;

    final field = FormField<T>(
      initialValue: matchedValue,
      validator: validator,
      builder: (fieldState) {
        return NbKeyboardDropdownTarget(
          onOpen: enabled
              ? () async {
                  final picked = await showNbSearchablePicker<T>(
                    context: context,
                    title: label ?? hint ?? 'Select Option',
                    items: sanitized,
                    itemLabel: itemLabel,
                    itemSubtitle: itemSubtitle,
                    itemValue: itemValue,
                    selected: matchedValue,
                    isDark: effectiveIsDark,
                    allowClear: allowClear,
                    clearLabel: clearLabel,
                  );
                  if (picked == null) return;
                  final next = picked.cleared ? null : picked.value;
                  fieldState.didChange(next);
                  onChanged?.call(next);
                }
              : null,
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            decoration: effectiveDeco.copyWith(
              errorText: fieldState.errorText,
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: effectiveIsDark
                          ? Colors.white10
                          : Colors.black.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${sanitized.length}',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: effectiveIsDark
                            ? Colors.white70
                            : Colors.black54,
                      ),
                    ),
                  ),
                  Icon(Icons.search_rounded, size: 18, color: mutedIconColor),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                    color: mutedIconColor,
                  ),
                  const SizedBox(width: 8),
                ],
              ),
            ),
            child: Text(
              hasSelection
                  ? selectedText
                  : (hint ?? 'Tap to search & select...'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                color: hasSelection ? primaryTextColor : hintTextColor,
              ),
            ),
          ),
        );
      },
    );
    if (!constrainWidth) return field;
    return NbFormDropdownWidth(maxWidth: maxWidth, child: field);
  }
}

/// Drop-in replacement for [DropdownButtonFormField] that auto-enables search
/// when [items] length exceeds [kNbDropdownSearchThreshold].
///
/// Preserves [value]/[initialValue], [onChanged], [validator], [decoration],
/// [isExpanded], colors, and icons. Search labels are derived from each
/// [DropdownMenuItem.child] via [nbDropdownItemLabel], or [itemLabel] when set.
class NbDropdownButtonFormField<T> extends StatelessWidget {
  const NbDropdownButtonFormField({
    super.key,
    required this.items,
    this.value,
    this.initialValue,
    this.onChanged,
    this.decoration = const InputDecoration(),
    this.validator,
    this.isExpanded = false,
    this.dropdownColor,
    this.style,
    this.icon,
    this.iconEnabledColor,
    this.hint,
    this.disabledHint,
    this.itemLabel,
    this.searchThreshold = kNbDropdownSearchThreshold,
    this.constrainWidth = false,
    this.maxWidth = NbFormMetrics.dropdownMaxWidth,
    this.autofocus = false,
    this.focusNode,
    this.onSaved,
    this.autovalidateMode,
    this.menuMaxHeight,
    this.borderRadius,
    this.enableFeedback,
    this.alignment = AlignmentDirectional.centerStart,
    this.selectedItemBuilder,
    this.isDense = false,
  });

  final List<DropdownMenuItem<T>>? items;
  final T? value;
  final T? initialValue;
  final ValueChanged<T?>? onChanged;
  final InputDecoration decoration;
  final FormFieldValidator<T>? validator;
  final bool isExpanded;
  final Color? dropdownColor;
  final TextStyle? style;
  final Widget? icon;
  final Color? iconEnabledColor;
  final Widget? hint;
  final Widget? disabledHint;
  final String Function(T item)? itemLabel;
  final int searchThreshold;
  final bool constrainWidth;
  final double maxWidth;
  final bool autofocus;
  final FocusNode? focusNode;
  final FormFieldSetter<T>? onSaved;
  final AutovalidateMode? autovalidateMode;
  final double? menuMaxHeight;
  final BorderRadius? borderRadius;
  final bool? enableFeedback;
  final AlignmentGeometry alignment;
  final DropdownButtonBuilder? selectedItemBuilder;
  final bool isDense;

  T? get _effectiveValue => value ?? initialValue;

  String _labelFor(T item) {
    if (itemLabel != null) return itemLabel!(item);
    final match = items?.where((e) => e.value == item);
    if (match != null && match.isNotEmpty) {
      final text = nbDropdownItemLabel(match.first.child);
      if (text.isNotEmpty) return text;
    }
    return '$item';
  }

  String get _pickerTitle {
    final label = decoration.labelText ?? decoration.hintText;
    if (label != null && label.trim().isNotEmpty) {
      return label.replaceAll('*', '').trim();
    }
    return 'Select option';
  }

  @override
  Widget build(BuildContext context) {
    final list = items ?? <DropdownMenuItem<T>>[];
    final values = <T>[];
    var hasNullChoice = false;
    var nullChoiceLabel = 'None';
    for (final e in list) {
      if (e.value == null) {
        hasNullChoice = true;
        final label = nbDropdownItemLabel(e.child);
        if (label.isNotEmpty) nullChoiceLabel = label;
      } else {
        values.add(e.value as T);
      }
    }

    // Native menu for small lists (or when onChanged is null / disabled).
    if (list.length <= searchThreshold || onChanged == null) {
      final native = DropdownButtonFormField<T>(
        initialValue: _effectiveValue,
        items: items,
        onChanged: onChanged,
        decoration: isDense
            ? decoration.copyWith(
                isDense: true,
                contentPadding:
                    decoration.contentPadding ??
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              )
            : decoration,
        validator: validator,
        isExpanded: isExpanded,
        dropdownColor: dropdownColor,
        style: style,
        icon: icon,
        iconEnabledColor: iconEnabledColor,
        hint: hint,
        disabledHint: disabledHint,
        autofocus: autofocus,
        focusNode: focusNode,
        onSaved: onSaved,
        autovalidateMode: autovalidateMode,
        menuMaxHeight: menuMaxHeight,
        borderRadius: borderRadius,
        enableFeedback: enableFeedback,
        alignment: alignment,
        selectedItemBuilder: selectedItemBuilder,
      );
      final wrapped = NbKeyboardDropdownMarker(child: native);
      if (!constrainWidth) return wrapped;
      return NbFormDropdownWidth(maxWidth: maxWidth, child: wrapped);
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final matched = _effectiveValue;
    final selectedText = matched != null ? _labelFor(matched) : '';
    final hasSelection = selectedText.isNotEmpty;
    final mutedIconColor =
        iconEnabledColor ?? (isDark ? Colors.white70 : const Color(0xFF475569));
    final primaryTextColor =
        style?.color ?? (isDark ? Colors.white : const Color(0xFF0F172A));
    final hintColor =
        decoration.hintStyle?.color ??
        (isDark ? Colors.white60 : const Color(0xFF64748B));

    final field = FormField<T>(
      initialValue: matched,
      validator: validator,
      onSaved: onSaved,
      autovalidateMode: autovalidateMode,
      builder: (fieldState) {
        return NbKeyboardDropdownTarget(
          focusNode: focusNode,
          autofocus: autofocus,
          onOpen: () async {
            final picked = await showNbSearchablePicker<T>(
              context: context,
              title: _pickerTitle,
              items: values,
              itemLabel: _labelFor,
              selected: matched,
              isDark: isDark,
              allowClear: hasNullChoice,
              clearLabel: nullChoiceLabel,
            );
            if (picked == null) return;
            if (picked.cleared) {
              fieldState.didChange(null);
              onChanged?.call(null);
              return;
            }
            final next = picked.value;
            if (next == null) return;
            fieldState.didChange(next);
            onChanged?.call(next);
          },
          borderRadius: BorderRadius.circular(10),
          child: InputDecorator(
            isEmpty: !hasSelection,
            decoration: decoration.copyWith(
              errorText: fieldState.errorText,
              suffixIcon:
                  decoration.suffixIcon ??
                  Icon(Icons.search_rounded, size: 20, color: mutedIconColor),
            ),
            child: Row(
              children: [
                Expanded(
                  child: hasSelection
                      ? (selectedItemBuilder != null && matched != null
                            ? Builder(
                                builder: (ctx) {
                                  final built = selectedItemBuilder!(ctx);
                                  final idx = values.indexOf(matched);
                                  if (idx >= 0 && idx < built.length) {
                                    return built[idx];
                                  }
                                  return Text(
                                    selectedText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        style ??
                                        TextStyle(
                                          fontSize: 13.5,
                                          color: primaryTextColor,
                                        ),
                                  );
                                },
                              )
                            : Text(
                                selectedText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    style ??
                                    TextStyle(
                                      fontSize: 13.5,
                                      color: primaryTextColor,
                                    ),
                              ))
                      : (decoration.labelText != null &&
                                decoration.labelText!.trim().isNotEmpty
                            ? const SizedBox.shrink()
                            : DefaultTextStyle(
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: hintColor,
                                ),
                                child:
                                    hint ??
                                    Text(
                                      decoration.hintText ?? 'Tap to search…',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                              )),
                ),
                icon ??
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: mutedIconColor,
                    ),
              ],
            ),
          ),
        );
      },
    );

    if (!constrainWidth) return field;
    return NbFormDropdownWidth(maxWidth: maxWidth, child: field);
  }
}

/// Drop-in replacement for [DropdownButton] with the same search threshold.
class NbDropdownButton<T> extends StatelessWidget {
  const NbDropdownButton({
    super.key,
    required this.items,
    this.value,
    this.onChanged,
    this.hint,
    this.disabledHint,
    this.underline,
    this.icon,
    this.iconEnabledColor,
    this.iconDisabledColor,
    this.iconSize = 24.0,
    this.isDense = false,
    this.isExpanded = false,
    this.itemHeight = kMinInteractiveDimension,
    this.focusColor,
    this.focusNode,
    this.autofocus = false,
    this.dropdownColor,
    this.menuMaxHeight,
    this.enableFeedback,
    this.alignment = AlignmentDirectional.centerStart,
    this.borderRadius,
    this.style,
    this.padding,
    this.itemLabel,
    this.searchThreshold = kNbDropdownSearchThreshold,
    this.pickerTitle,
    this.selectedItemBuilder,
  });

  final List<DropdownMenuItem<T>>? items;
  final T? value;
  final ValueChanged<T?>? onChanged;
  final Widget? hint;
  final Widget? disabledHint;
  final Widget? underline;
  final Widget? icon;
  final Color? iconEnabledColor;
  final Color? iconDisabledColor;
  final double iconSize;
  final bool isDense;
  final bool isExpanded;
  final double? itemHeight;
  final Color? focusColor;
  final FocusNode? focusNode;
  final bool autofocus;
  final Color? dropdownColor;
  final double? menuMaxHeight;
  final bool? enableFeedback;
  final AlignmentGeometry alignment;
  final BorderRadius? borderRadius;
  final TextStyle? style;
  final EdgeInsetsGeometry? padding;
  final String Function(T item)? itemLabel;
  final int searchThreshold;
  final String? pickerTitle;
  final DropdownButtonBuilder? selectedItemBuilder;

  String _labelFor(T item) {
    if (itemLabel != null) return itemLabel!(item);
    final match = items?.where((e) => e.value == item);
    if (match != null && match.isNotEmpty) {
      final text = nbDropdownItemLabel(match.first.child);
      if (text.isNotEmpty) return text;
    }
    return '$item';
  }

  @override
  Widget build(BuildContext context) {
    final list = items ?? <DropdownMenuItem<T>>[];
    final values = <T>[
      for (final e in list)
        if (e.value != null) e.value as T,
    ];

    if (list.length <= searchThreshold || onChanged == null) {
      return NbKeyboardDropdownMarker(
        child: DropdownButton<T>(
          items: items,
          value: value,
          onChanged: onChanged,
          hint: hint,
          disabledHint: disabledHint,
          underline: underline,
          icon: icon,
          iconEnabledColor: iconEnabledColor,
          iconDisabledColor: iconDisabledColor,
          iconSize: iconSize,
          isDense: isDense,
          isExpanded: isExpanded,
          itemHeight: itemHeight,
          focusColor: focusColor,
          focusNode: focusNode,
          autofocus: autofocus,
          dropdownColor: dropdownColor,
          menuMaxHeight: menuMaxHeight,
          enableFeedback: enableFeedback,
          alignment: alignment,
          borderRadius: borderRadius,
          style: style,
          padding: padding,
          selectedItemBuilder: selectedItemBuilder,
        ),
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedText = value != null ? _labelFor(value as T) : '';
    final hasSelection = selectedText.isNotEmpty;

    return NbKeyboardDropdownTarget(
      focusNode: focusNode,
      autofocus: autofocus,
      borderRadius: borderRadius ?? BorderRadius.circular(8),
      onOpen: onChanged == null
          ? null
          : () async {
              final picked = await showNbSearchablePicker<T>(
                context: context,
                title: pickerTitle ?? 'Select option',
                items: values,
                itemLabel: _labelFor,
                selected: value,
                isDark: isDark,
              );
              if (picked == null || picked.cleared || picked.value == null) {
                return;
              }
              onChanged?.call(picked.value);
            },
      child: InputDecorator(
        isEmpty: !hasSelection,
        decoration: const InputDecoration(
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
        child: Row(
          mainAxisSize: isExpanded ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (isExpanded)
              Expanded(
                child: Text(
                  hasSelection
                      ? selectedText
                      : (nbDropdownItemLabel(hint).isEmpty
                            ? 'Select…'
                            : nbDropdownItemLabel(hint)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              )
            else
              Flexible(
                child: Text(
                  hasSelection
                      ? selectedText
                      : (nbDropdownItemLabel(hint).isEmpty
                            ? 'Select…'
                            : nbDropdownItemLabel(hint)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style,
                ),
              ),
            icon ??
                Icon(
                  Icons.arrow_drop_down,
                  size: iconSize,
                  color: iconEnabledColor,
                ),
          ],
        ),
      ),
    );
  }
}

class _SearchablePickerSheet<T> extends StatefulWidget {
  const _SearchablePickerSheet({
    required this.title,
    required this.items,
    required this.itemLabel,
    this.itemSubtitle,
    this.itemValue,
    this.selected,
    required this.isDark,
    this.allowClear = false,
    this.clearLabel = 'None',
    this.asBottomSheet = false,
  });

  final String title;
  final List<T> items;
  final String Function(T item) itemLabel;
  final String Function(T item)? itemSubtitle;
  final dynamic Function(T item)? itemValue;
  final T? selected;
  final bool isDark;
  final bool allowClear;
  final String clearLabel;
  final bool asBottomSheet;

  @override
  State<_SearchablePickerSheet<T>> createState() =>
      _SearchablePickerSheetState<T>();
}

class _SearchablePickerSheetState<T> extends State<_SearchablePickerSheet<T>> {
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _highlightKey = GlobalKey();
  String _filter = '';
  int _highlightIndex = 0;

  @override
  void initState() {
    super.initState();
    _highlightIndex = _indexOfSelected(_filteredList);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _isItemEqual(T a, T b) {
    if (widget.itemValue != null) {
      return widget.itemValue!(a) == widget.itemValue!(b);
    }
    return a == b;
  }

  List<T> get _filteredList {
    final q = _filter.trim().toLowerCase();
    if (q.isEmpty) return widget.items;
    return widget.items.where((it) {
      final labelMatch = widget.itemLabel(it).toLowerCase().contains(q);
      final subtitleMatch =
          widget.itemSubtitle != null &&
          widget.itemSubtitle!(it).toLowerCase().contains(q);
      return labelMatch || subtitleMatch;
    }).toList();
  }

  int _indexOfSelected(List<T> list) {
    if (widget.selected == null || list.isEmpty) return 0;
    final i = list.indexWhere((it) => _isItemEqual(it, widget.selected as T));
    return i >= 0 ? i : 0;
  }

  void _setFilter(String value) {
    setState(() {
      _filter = value;
      _highlightIndex = _indexOfSelected(_filteredList);
    });
  }

  void _moveHighlight(int delta) {
    final list = _filteredList;
    if (list.isEmpty) return;
    setState(() {
      _highlightIndex = (_highlightIndex + delta).clamp(0, list.length - 1);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _highlightKey.currentContext;
      if (ctx != null) {
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.4,
          duration: const Duration(milliseconds: 80),
        );
      }
    });
  }

  void _selectHighlighted() {
    final list = _filteredList;
    if (list.isEmpty) return;
    final i = _highlightIndex.clamp(0, list.length - 1);
    Navigator.pop(context, NbSearchablePickerSelection<T>.value(list[i]));
  }

  KeyEventResult _onPickerKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (_searchFocus.hasFocus) return KeyEventResult.ignored;
      _selectHighlighted();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape) {
      Navigator.pop(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final width = mediaQuery.size.width;
    final keyboard = mediaQuery.viewInsets.bottom;
    final isTablet =
        width >= AppBreakpoints.phone && width < AppBreakpoints.tablet;
    final isDesktop = width >= AppBreakpoints.tablet;

    final cardBg = widget.isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final borderColor = widget.isDark
        ? const Color(0xFF2E2E2E)
        : const Color(0xFFE5E7EB);
    final textPrimary = widget.isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = widget.isDark ? Colors.white60 : const Color(0xFF6B7280);
    const goldAccent = Color(0xFFE5A93C);

    final filtered = _filteredList;

    final maxSheetWidth = isDesktop
        ? 540.0
        : isTablet
        ? 480.0
        : double.infinity;
    final maxSheetHeight =
        (mediaQuery.size.height - keyboard) *
        (widget.asBottomSheet ? 0.88 : 0.82);

    final highlightFill = widget.isDark
        ? Colors.white.withValues(alpha: 0.08)
        : const Color(0xFF0F172A).withValues(alpha: 0.06);

    final sheet = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onPickerKey,
      child: Material(
        color: cardBg,
        elevation: widget.asBottomSheet ? 0 : 8,
        shape: RoundedRectangleBorder(
          borderRadius: widget.asBottomSheet
              ? const BorderRadius.vertical(top: Radius.circular(20))
              : BorderRadius.circular(16),
          side: BorderSide(color: borderColor),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxSheetWidth,
            maxHeight: maxSheetHeight.clamp(280.0, 720.0),
            minWidth: widget.asBottomSheet ? 0 : 320,
          ),
          child: Padding(
            padding: EdgeInsets.only(
              bottom: widget.asBottomSheet ? keyboard : 0,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.asBottomSheet)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 4),
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: textMuted.withValues(alpha: 0.45),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        color: goldAccent,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: textPrimary,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: goldAccent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${filtered.length} of ${widget.items.length}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: goldAccent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Close',
                        icon: Icon(
                          Icons.close_rounded,
                          color: textMuted,
                          size: 20,
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: TextField(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    style: TextStyle(color: textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: 'Type to search…',
                      hintStyle: TextStyle(color: textMuted, fontSize: 13),
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: textMuted,
                        size: 18,
                      ),
                      suffixIcon: _filter.isNotEmpty
                          ? IconButton(
                              tooltip: 'Clear search',
                              icon: Icon(
                                Icons.clear_rounded,
                                color: textMuted,
                                size: 16,
                              ),
                              onPressed: () {
                                _searchCtrl.clear();
                                _setFilter('');
                                _searchFocus.requestFocus();
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: widget.isDark
                          ? const Color(0xFF141414)
                          : const Color(0xFFF3F4F6),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: borderColor),
                      ),
                      focusedBorder: const OutlineInputBorder(
                        borderRadius: BorderRadius.all(Radius.circular(10)),
                        borderSide: BorderSide(color: goldAccent, width: 1.5),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      isDense: true,
                    ),
                    onChanged: _setFilter,
                    onSubmitted: (_) => _selectHighlighted(),
                  ),
                ),
                if (widget.allowClear)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => Navigator.pop(
                        context,
                        NbSearchablePickerSelection<T>.cleared(),
                      ),
                      child: Text(widget.clearLabel),
                    ),
                  ),
                const SizedBox(height: 4),
                Divider(height: 1, color: borderColor),
                Flexible(
                  child: filtered.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.search_off_rounded,
                                size: 36,
                                color: textMuted,
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'No matching items found',
                                style: TextStyle(
                                  color: textMuted,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          shrinkWrap: true,
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.only(bottom: 12),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: borderColor.withValues(alpha: 0.6),
                          ),
                          itemBuilder: (ctx, i) {
                            final item = filtered[i];
                            final isSelected =
                                widget.selected != null &&
                                _isItemEqual(item, widget.selected as T);
                            final isHighlighted = i == _highlightIndex;
                            final label = widget.itemLabel(item);
                            final subtitle = widget.itemSubtitle?.call(item);

                            return Material(
                              key: isHighlighted ? _highlightKey : null,
                              color: isHighlighted
                                  ? highlightFill
                                  : (isSelected
                                        ? goldAccent.withValues(alpha: 0.12)
                                        : Colors.transparent),
                              child: InkWell(
                                onTap: () => Navigator.pop(
                                  context,
                                  NbSearchablePickerSelection<T>.value(item),
                                ),
                                onHover: (hovering) {
                                  if (hovering && _highlightIndex != i) {
                                    setState(() => _highlightIndex = i);
                                  }
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 11,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              label,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight:
                                                    isSelected || isHighlighted
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: isSelected
                                                    ? goldAccent
                                                    : textPrimary,
                                              ),
                                            ),
                                            if (subtitle != null &&
                                                subtitle.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                subtitle,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: textMuted,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      if (isSelected)
                                        const Icon(
                                          Icons.check_circle_rounded,
                                          color: goldAccent,
                                          size: 18,
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (widget.asBottomSheet) {
      return SafeArea(
        top: false,
        child: Align(alignment: Alignment.bottomCenter, child: sheet),
      );
    }

    return Center(child: sheet);
  }
}
