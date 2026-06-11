class SearchHighlightRange {
  final int start;
  final int end;

  const SearchHighlightRange(this.start, this.end);
}

class SearchHighlightHelper {
  static List<String> keywords(String query, {int minLength = 2}) {
    final normalized = query.toLowerCase().trim();
    if (normalized.length < minLength) return const [];

    final parts = normalized
        .split(RegExp(r'[\s\.,;:!?()\[\]{}"“”‘’\-–—/\\]+'))
        .map((part) => part.trim())
        .where((part) => part.length >= minLength)
        .toList();

    final seen = <String>{};
    return [
      for (final part in parts)
        if (seen.add(part)) part,
    ];
  }

  static List<SearchHighlightRange> ranges(String text, String query) {
    final cleanQuery = query.toLowerCase().trim();
    if (text.isEmpty || cleanQuery.length < 2) return const [];

    final lowerText = text.toLowerCase();
    final candidates = <String>[];
    final seenCandidates = <String>{};

    void addCandidate(String value) {
      final trimmed = value.trim();
      if (trimmed.length >= 2 && seenCandidates.add(trimmed)) {
        candidates.add(trimmed);
      }
    }

    addCandidate(cleanQuery);
    for (final keyword in keywords(cleanQuery)) {
      addCandidate(keyword);
    }

    final ranges = <SearchHighlightRange>[];

    bool overlaps(int start, int end) {
      return ranges.any((range) => start < range.end && end > range.start);
    }

    for (final candidate in candidates) {
      var searchStart = 0;
      while (searchStart < lowerText.length) {
        final matchStart = lowerText.indexOf(candidate, searchStart);
        if (matchStart < 0) break;
        final matchEnd = matchStart + candidate.length;
        if (!overlaps(matchStart, matchEnd)) {
          ranges.add(SearchHighlightRange(matchStart, matchEnd));
        }
        searchStart = matchEnd;
      }
    }

    ranges.sort((a, b) => a.start.compareTo(b.start));
    return ranges;
  }
}
