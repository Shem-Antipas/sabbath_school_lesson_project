class SearchHighlightRange {
  final int start;
  final int end;

  const SearchHighlightRange(this.start, this.end);
}

class SearchHighlightHelper {
  static final RegExp _termPattern = RegExp(
    r"[A-Za-zÀ-ÿ0-9]+(?:['’][A-Za-zÀ-ÿ0-9]+)?",
  );

  static const Set<String> _stopwords = {
    'the',
    'a',
    'an',
    'is',
    'are',
    'was',
    'were',
    'be',
    'been',
    'in',
    'on',
    'at',
    'to',
    'for',
    'of',
    'and',
    'or',
    'but',
    'it',
    'this',
    'that',
    'with',
    'as',
    'by',
    'from',
    'not',
    'he',
    'she',
    'they',
    'we',
    'you',
    'his',
    'her',
    'their',
  };

  static List<String> keywords(String query, {int minLength = 3}) {
    final normalized = query.toLowerCase().trim();
    if (normalized.length < minLength) return const [];

    final parts = _terms(normalized)
        .where((part) => part.length >= minLength)
        .where((part) => !_stopwords.contains(part))
        .toList();

    final seen = <String>{};
    return [
      for (final part in parts)
        if (seen.add(part)) part,
    ];
  }

  static List<SearchHighlightRange> ranges(
    String text,
    String query, {
    bool allowKeywordFallback = true,
  }) {
    final cleanQuery = query.trim();
    if (text.isEmpty || cleanQuery.length < 2) return const [];

    final phraseMatches = phraseRanges(text, cleanQuery);
    if (phraseMatches.isNotEmpty) return phraseMatches;

    final terms = _terms(cleanQuery);
    if (terms.length > 1 && !allowKeywordFallback) return const [];

    final candidates = terms.length == 1 && terms.first.length >= 2
        ? <String>[terms.first]
        : keywords(cleanQuery);
    if (candidates.isEmpty) return const [];

    final ranges = <SearchHighlightRange>[];
    final seen = <String>{};
    for (final candidate in candidates) {
      final normalized = candidate.toLowerCase();
      if (!seen.add(normalized)) continue;

      final matcher = RegExp(RegExp.escape(candidate), caseSensitive: false);
      for (final match in matcher.allMatches(text)) {
        if (!_isWholeWordMatch(text, match.start, match.end)) continue;
        if (_overlaps(ranges, match.start, match.end)) continue;
        ranges.add(SearchHighlightRange(match.start, match.end));
      }
    }

    ranges.sort((a, b) => a.start.compareTo(b.start));
    return ranges;
  }

  static List<SearchHighlightRange> phraseRanges(String text, String query) {
    final terms = _terms(query);
    if (text.isEmpty || terms.length < 2) return const [];

    const separator = r'[\s\u00A0\.,;:!?()\[\]{}"“”‘’\-–—/\\]+';
    final phrasePattern = terms.map(RegExp.escape).join(separator);
    final matcher = RegExp(phrasePattern, caseSensitive: false);

    final ranges = <SearchHighlightRange>[];
    for (final match in matcher.allMatches(text)) {
      if (!_isWholeWordMatch(text, match.start, match.end)) continue;
      ranges.add(SearchHighlightRange(match.start, match.end));
    }
    ranges.sort((a, b) => a.start.compareTo(b.start));
    return ranges;
  }

  static bool hasPhraseMatch(String text, String query) {
    return phraseRanges(text, query).isNotEmpty;
  }

  static int countMatches(
    String text,
    String query, {
    bool allowKeywordFallback = true,
  }) {
    return ranges(
      text,
      query,
      allowKeywordFallback: allowKeywordFallback,
    ).length;
  }

  static SearchHighlightRange? firstRange(
    String text,
    String query, {
    bool allowKeywordFallback = true,
  }) {
    final found = ranges(
      text,
      query,
      allowKeywordFallback: allowKeywordFallback,
    );
    return found.isEmpty ? null : found.first;
  }

  static List<String> _terms(String query) {
    return _termPattern
        .allMatches(query.toLowerCase())
        .map((match) => match.group(0) ?? '')
        .where((term) => term.isNotEmpty)
        .toList();
  }

  static bool _overlaps(List<SearchHighlightRange> ranges, int start, int end) {
    return ranges.any((range) => start < range.end && end > range.start);
  }

  static bool _isWholeWordMatch(String text, int start, int end) {
    final before = start <= 0 ? null : text.codeUnitAt(start - 1);
    final after = end >= text.length ? null : text.codeUnitAt(end);
    return !_isWordCodeUnit(before) && !_isWordCodeUnit(after);
  }

  static bool _isWordCodeUnit(int? code) {
    if (code == null) return false;
    return (code >= 48 && code <= 57) ||
        (code >= 65 && code <= 90) ||
        (code >= 97 && code <= 122) ||
        (code >= 192 && code <= 255);
  }
}
