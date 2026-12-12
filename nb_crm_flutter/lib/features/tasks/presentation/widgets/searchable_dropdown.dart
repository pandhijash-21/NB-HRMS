import 'package:flutter/material.dart';

import '../../../../core/widgets/nb_searchable_dropdown.dart';

/// Task-module searchable select.
///
/// Routes through the shared [NbSearchableDropdown] / [showNbSearchablePicker]
/// stack so the app-wide >[kNbDropdownSearchThreshold] search rule applies.
/// For ≤ threshold items this still opens the searchable picker (task flows
/// historically always searched); the threshold native-menu path is available
/// via [forceAlwaysSearch] = false.
class SearchableDropdown<T> extends StatelessWidget {
  const SearchableDropdown({
    super.key,
    required this.label,
    required this.items,
    required this.itemLabel,
    required this.itemValue,
    this.value,
    this.onChanged,
    this.helperText,
    this.hint = 'Search…',
    this.allowClear = false,
    this.clearLabel = 'None',
    this.forceAlwaysSearch = true,
  });

  final String label;
  final List<T> items;
  final String Function(T item) itemLabel;
  final String Function(T item) itemValue;
  final String? value;
  final ValueChanged<String?>? onChanged;
  final String? helperText;
  final String hint;
  final bool allowClear;
  final String clearLabel;

  /// When true (default), always use the searchable picker so existing task
  /// UX is unchanged even for short lists.
  final bool forceAlwaysSearch;

  T? get _selectedItem {
    if (value == null) return null;
    for (final item in items) {
      if (itemValue(item) == value) return item;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return NbSearchableDropdown<T>(
      items: items,
      itemLabel: itemLabel,
      itemValue: itemValue,
      value: _selectedItem,
      onChanged: onChanged == null
          ? null
          : (item) => onChanged!(item == null ? null : itemValue(item)),
      label: label,
      hint: hint,
      allowClear: allowClear,
      clearLabel: clearLabel,
      filterSuperadmin: false,
      constrainWidth: false,
      searchThreshold: forceAlwaysSearch ? 0 : kNbDropdownSearchThreshold,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        helperText: helperText,
      ),
    );
  }
}
