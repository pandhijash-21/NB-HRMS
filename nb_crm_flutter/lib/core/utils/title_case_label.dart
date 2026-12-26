const _acronyms = {
  'HR',
  'HOD',
  'CEO',
  'CFO',
  'COO',
  'GM',
  'IT',
  'PO',
  'PR',
  'ERP',
  'CRM',
  'NB',
  'VC',
  'HOI',
  'MD',
  'CA',
};

String titleCaseLabel(String? raw) {
  final spaced = (raw ?? '')
      .replaceAll(RegExp(r'[_-]+'), ' ')
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (spaced.isEmpty) return '';
  return spaced.split(' ').where((w) => w.isNotEmpty).map((word) {
    final upper = word.toUpperCase();
    if (_acronyms.contains(upper)) return upper;
    if (word == upper && word.length <= 3 && RegExp(r'^[A-Z0-9]+$').hasMatch(word)) {
      return upper;
    }
    return word[0].toUpperCase() + word.substring(1).toLowerCase();
  }).join(' ');
}

String canonicalRoleKey(String? name) {
  return (name ?? '').toUpperCase().replaceAll(RegExp(r'[\s_-]+'), '');
}
