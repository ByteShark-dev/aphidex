/// Case- and accent-insensitive matching for catalog labels and identifiers.
String normalizeSearchText(String text) {
  const groups = {
    'a': 'áàâãäåā',
    'c': 'çćč',
    'e': 'éèêëē',
    'i': 'íìîïī',
    'n': 'ñń',
    'o': 'óòôõöøō',
    'u': 'úùûüū',
    'y': 'ýÿ',
    'е': 'ё',
  };
  var normalized = text.toLowerCase().trim();
  for (final entry in groups.entries) {
    normalized = normalized.replaceAll(RegExp('[${entry.value}]'), entry.key);
  }
  return normalized
      .replaceAll(RegExp(r'[\u0300-\u036f]'), '')
      .replaceAll(RegExp(r'[_\s-]+'), ' ')
      .trim();
}

bool matchesSearch(String query, Iterable<String> values) {
  final needle = normalizeSearchText(query);
  return needle.isEmpty ||
      values.any((value) => normalizeSearchText(value).contains(needle));
}
