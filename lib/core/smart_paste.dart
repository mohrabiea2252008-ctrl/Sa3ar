// Turns copied text into a search: a product name as it is, a product link into its name.

/// The words to search for, or null when [raw] holds nothing worth searching.
String? searchFromCopied(String? raw) {
  var s = (raw ?? '').trim();
  if (s.isEmpty) return null;
  final link = RegExp(r'https?://\S+').firstMatch(s)?.group(0);
  if (link != null) {
    // "Look at this: https://..." keeps the link's name; the words around it are chat.
    final parts = Uri.tryParse(link)?.pathSegments ?? const [];
    String? best;
    for (final p in parts) {
      final words = p
          .replaceAll(RegExp(r'\.(html?|php|aspx)$'), '')
          .split(RegExp(r'[-_+\s]+'))
          .where((w) => w.isNotEmpty)
          .toList();
      // The product name is the longest piece with several words.
      if (words.length < 2 || words.length < (best?.split(' ').length ?? 0)) {
        continue;
      }
      best = words.join(' ');
    }
    if (best == null) return null;
    s = best;
  }
  s = s.split('\n').first.replaceAll(RegExp(r'\s+'), ' ').trim();
  // Codes and ids at the end of a link are not part of the name.
  s = s.replaceAll(
    RegExp(r'\s+(p|dp|sku|id)?\d{6,}$', caseSensitive: false),
    '',
  );
  if (s.length < 2 || !RegExp(r'[A-Za-z\u0600-\u06FF]').hasMatch(s))
    return null;
  if (s.length > 80) s = s.substring(0, 80).replaceAll(RegExp(r'\s+\S*$'), '');
  return s;
}
