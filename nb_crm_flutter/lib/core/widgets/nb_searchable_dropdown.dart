import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'nb_form_layout.dart';

/// An adaptive, searchable dropdown field.
///
/// Rules:
/// - If [items] count is <= [searchThreshold] (default 10): displays as a standard dropdown.
/// - If [items] count is > [searchThreshold] (10+): opens an interactive searchable picker modal.
/// - If [filterSuperadmin] is true (default): automatically removes any item whose label
///   or string representation contains 'superadmin'.
class NbSearchableDropdown<T> extends StatelessWidget {
  const NbSearchableDropdown({
    super.key,
    required this.items,
    required this.itemLabel,
    this.value,
    this.onChanged,
    this.itemSubtitle,
    this.itemValue,
    this.searchThreshold = 10,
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
      prefixIcon: decoration?.prefixIcon ??
          (prefixIcon != null ? Icon(prefixIcon, size: 20) : null),
    );

    final effectiveFill = effectiveDeco.fillColor;
    final effectiveIsDark = effectiveFill != null
        ? ThemeData.estimateBrightnessForColor(effectiveFill) == Brightness.dark
        : isDark;
    final primaryTextColor =
        effectiveIsDark ? Colors.white : const Color(0xFF0F172A);
    final mutedIconColor =
        effectiveIsDark ? Colors.white70 : const Color(0xFF475569);
    final hintTextColor = effectiveDeco.hintStyle?.color ??
        (effectiveIsDark ? Colors.white60 : const Color(0xFF64748B));

    // If 10 or fewer items, render as standard DropdownButtonFormField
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
              style: TextStyle(
                color: primaryTextColor,
                fontSize: 13.5,
              ),
            ),
          );
        }).toList(),
        onChanged: enabled ? onChanged : null,
        decoration: effectiveDeco,
        dropdownColor: dropdownColor ??
            (effectiveIsDark ? const Color(0xFF1E1E1E) : Colors.white),
        icon: Icon(Icons.keyboard_arrow_down_rounded, color: mutedIconColor),
        validator: validator,
      );
      if (!constrainWidth) return dropdown;
      return NbFormDropdownWidth(maxWidth: maxWidth, child: dropdown);
    }

    // More than 10 items: Interactive Searchable Field
    final selectedText = matchedValue != null ? itemLabel(matchedValue) : '';
    final hasSelection = selectedText.isNotEmpty;

    final field = FormField<T>(
      initialValue: matchedValue,
      validator: validator,
      builder: (fieldState) {
        return InkWell(
          onTap: enabled
              ? () async {
                  final picked = await showModalBottomSheet<T>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: false,
                    backgroundColor: Colors.transparent,
                    builder: (ctx) => _SearchablePickerSheet<T>(
                      title: label ?? hint ?? 'Select Option',
                      items: sanitized,
                      itemLabel: itemLabel,
                      itemSubtitle: itemSubtitle,
                      itemValue: itemValue,
                      selected: matchedValue,
                      isDark: effectiveIsDark,
                    ),
                  );
                  if (picked != null) {
                    fieldState.didChange(picked);
                    onChanged?.call(picked);
                  }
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
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                        color: effectiveIsDark ? Colors.white70 : Colors.black54,
                      ),
                    ),
                  ),
                  Icon(Icons.search_rounded, size: 18, color: mutedIconColor),
                  const SizedBox(width: 4),
                  Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: mutedIconColor),
                  const SizedBox(width: 8),
                ],
              ),
            ),
            child: Text(
              hasSelection ? selectedText : (hint ?? 'Tap to search & select...'),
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

class _SearchablePickerSheet<T> extends StatefulWidget {
  const _SearchablePickerSheet({
    required this.title,
    required this.items,
    required this.itemLabel,
    this.itemSubtitle,
    this.itemValue,
    this.selected,
    required this.isDark,
  });

  final String title;
  final List<T> items;
  final String Function(T item) itemLabel;
  final String Function(T item)? itemSubtitle;
  final dynamic Function(T item)? itemValue;
  final T? selected;
  final bool isDark;

  @override
  State<_SearchablePickerSheet<T>> createState() => _SearchablePickerSheetState<T>();
}

class _SearchablePickerSheetState<T> extends State<_SearchablePickerSheet<T>> {
  final _searchCtrl = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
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
      final subtitleMatch = widget.itemSubtitle != null &&
          widget.itemSubtitle!(it).toLowerCase().contains(q);
      return labelMatch || subtitleMatch;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final isDesktop = mediaQuery.size.width > 700;
    final cardBg = widget.isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final borderColor = widget.isDark ? const Color(0xFF2E2E2E) : const Color(0xFFE5E7EB);
    final textPrimary = widget.isDark ? Colors.white : const Color(0xFF111827);
    final textMuted = widget.isDark ? Colors.white60 : const Color(0xFF6B7280);
    const goldAccent = Color(0xFFE5A93C);

    final filtered = _filteredList;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 540 : double.infinity,
          maxHeight: mediaQuery.size.height * 0.85,
        ),
        child: Container(
          margin: isDesktop ? const EdgeInsets.all(24) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: isDesktop
                ? BorderRadius.circular(16)
                : const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: borderColor),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
                child: Row(
                  children: [
                    const Icon(Icons.search_rounded, color: goldAccent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.title,
                        style: GoogleFonts.inter(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          color: textPrimary,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
                      icon: Icon(Icons.close_rounded, color: textMuted, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              // Search Bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  style: TextStyle(color: textPrimary, fontSize: 14),
                  decoration: InputDecoration(
                    hintText: 'Type to search items...',
                    hintStyle: TextStyle(color: textMuted, fontSize: 13),
                    prefixIcon: Icon(Icons.search_rounded, color: textMuted, size: 18),
                    suffixIcon: _filter.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.clear_rounded, color: textMuted, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _filter = '');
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
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    isDense: true,
                  ),
                  onChanged: (v) => setState(() => _filter = v),
                ),
              ),
              const SizedBox(height: 8),
              Divider(height: 1, color: borderColor),

              // List Items
              Flexible(
                child: filtered.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(40),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded, size: 36, color: textMuted),
                            const SizedBox(height: 10),
                            Text(
                              'No matching items found',
                              style: TextStyle(color: textMuted, fontSize: 13),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: borderColor.withValues(alpha: 0.6)),
                        itemBuilder: (ctx, i) {
                          final item = filtered[i];
                          final isSelected = widget.selected != null && _isItemEqual(item, widget.selected as T);
                          final label = widget.itemLabel(item);
                          final subtitle = widget.itemSubtitle?.call(item);

                          return Material(
                            color: isSelected
                                ? goldAccent.withValues(alpha: 0.12)
                                : Colors.transparent,
                            child: InkWell(
                              onTap: () => Navigator.pop(context, item),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            label,
                                            style: TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                              color: isSelected ? goldAccent : textPrimary,
                                            ),
                                          ),
                                          if (subtitle != null && subtitle.isNotEmpty) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              subtitle,
                                              style: TextStyle(fontSize: 11, color: textMuted),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    if (isSelected)
                                      const Icon(Icons.check_circle_rounded, color: goldAccent, size: 18),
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
    );
  }
}
