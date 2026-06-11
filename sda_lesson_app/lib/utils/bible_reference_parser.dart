import 'package:flutter/foundation.dart';
import '../services/bible_api_service.dart';

class BibleReferenceParser {
  static const String _rangeDashPattern =
      r'(?:[–—-]|&ndash;|&mdash;|&#8211;|&#x2013;|&#8212;|&#x2014;)';

  static final RegExp referenceCandidateRegex = RegExp(
    r'\b((?:[1-3]|I{1,3})?\s*(?:[A-Za-zÀ-ÿ]+\.?\s*){1,4}\d{1,3}(?:(?::\d{1,3}(?:\s*' +
        _rangeDashPattern +
        r'\s*\d{1,3})?(?:\s*,\s*\d{1,3}(?:\s*' +
        _rangeDashPattern +
        r'\s*\d{1,3})?(?!\s*[A-Za-zÀ-ÿ]))*)|(?:\s*' +
        _rangeDashPattern +
        r'\s*\d{1,3})|(?:\s*,\s*\d{1,3}(?:\s*' +
        _rangeDashPattern +
        r'\s*\d{1,3})?(?!\s*[A-Za-zÀ-ÿ]))+)?)',
    caseSensitive: false,
  );

  static Map<String, dynamic> parse(
    String ref,
    String Function(String) getBookId,
  ) {
    try {
      String clean = ref.trim();
      if (clean.isEmpty) return {};

      clean = clean
          .replaceAll('&ndash;', '-')
          .replaceAll('&mdash;', '-')
          .replaceAll('&#8211;', '-')
          .replaceAll('&#x2013;', '-')
          .replaceAll('&#8212;', '-')
          .replaceAll('&#x2014;', '-')
          .replaceAll('–', '-')
          .replaceAll('—', '-')
          .replaceAll(RegExp(r'\s+'), ' ')
          .replaceAll(RegExp("^[\\(\\[\\{\\\"']+"), '')
          .replaceAll(RegExp("[\\)\\]\\}\\.,;:\\\"'\\s]+\$"), '')
          .trim();
      if (clean.isEmpty) return {};

      final looseMatch = RegExp(
        r'^((?:[1-3]|I{1,3})?\s*[A-Za-zÀ-ÿ][A-Za-zÀ-ÿ\.\s]{0,40}?)\s+(.+)$',
        caseSensitive: false,
      ).firstMatch(clean);

      if (looseMatch != null) {
        final looseBookName = (looseMatch.group(1) ?? '').trim();
        final looseRemainder = (looseMatch.group(2) ?? '').trim();
        final looseBookId = getBookId(looseBookName);
        if (looseBookId.isNotEmpty &&
            _singleChapterBooks.contains(looseBookId) &&
            looseRemainder.isNotEmpty) {
          final normalizedRemainder = looseRemainder
              .replaceAll('–', '-')
              .replaceAll('—', '-')
              .replaceAll(RegExp(r'\s+'), '');
          final singleChapterPattern = RegExp(
            r'^\d{1,3}(?:-\d{1,3})?(?:,\d{1,3}(?:-\d{1,3})?)*$',
          );
          if (singleChapterPattern.hasMatch(normalizedRemainder)) {
            return {
              'bookId': looseBookId,
              'chapter': 1,
              'verseString': normalizedRemainder,
              'fullName':
                  BibleApiService.englishNames[looseBookId] ?? looseBookName,
            };
          }
        }
      }

      final match = RegExp(
        r'^((?:[1-3]|I{1,3})?\s*[A-Za-zÀ-ÿ][A-Za-zÀ-ÿ\.\s]{0,40}?)\s*(\d{1,3})(?:\s*:\s*([\d,\-\s]+))?$',
        caseSensitive: false,
      ).firstMatch(clean);
      if (match == null) return {};

      final bookName = (match.group(1) ?? '').trim();
      final chapter = int.tryParse((match.group(2) ?? '').trim()) ?? 0;
      if (bookName.isEmpty || chapter <= 0) return {};

      final verseString = (match.group(3) ?? '')
          .replaceAll(RegExp(r'\s+'), '')
          .trim();
      String bookId = getBookId(bookName);
      if (bookId.isEmpty) return {};

      // Support single-chapter books when referenced like "Jude 6" or "Yuda 6".
      if (_singleChapterBooks.contains(bookId)) {
        final afterBook = clean.substring(bookName.length).trim();
        final normalizedAfterBook = afterBook
            .replaceAll('–', '-')
            .replaceAll('—', '-')
            .replaceAll(RegExp(r'\s+'), '');
        final verseListPattern = RegExp(
          r'^\d{1,3}(?:-\d{1,3})?(?:,\d{1,3}(?:-\d{1,3})?)*$',
        );

        if (verseListPattern.hasMatch(normalizedAfterBook)) {
          return {
            'bookId': bookId,
            'chapter': 1,
            'verseString': normalizedAfterBook,
            'fullName': BibleApiService.englishNames[bookId] ?? bookName,
          };
        }

        if (verseString.isEmpty) {
          return {
            'bookId': bookId,
            'chapter': 1,
            'verseString': chapter.toString(),
            'fullName': BibleApiService.englishNames[bookId] ?? bookName,
          };
        }
      }

      String fullName = BibleApiService.englishNames[bookId] ?? bookName;

      return {
        'bookId': bookId,
        'chapter': chapter,
        'verseString': verseString,
        'fullName': fullName,
      };
    } catch (e) {
      debugPrint("Parsing error: $e");
      return {};
    }
  }

  static String? extractFirstValidReference(
    String input,
    String Function(String) getBookId,
  ) {
    final normalized = input
        .replaceAll('\u00A0', ' ')
        .replaceAll('&ndash;', '-')
        .replaceAll('&mdash;', '-')
        .replaceAll('&#8211;', '-')
        .replaceAll('&#x2013;', '-')
        .replaceAll('&#8212;', '-')
        .replaceAll('&#x2014;', '-')
        .replaceAll('—', '-')
        .replaceAll('–', '-')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (normalized.isEmpty) return null;

    for (final match in referenceCandidateRegex.allMatches(normalized)) {
      final candidate = (match.group(1) ?? '').trim();
      if (candidate.isEmpty) continue;

      final parsed = parse(candidate, getBookId);
      if (parsed.isNotEmpty) {
        return candidate;
      }

      final suffix = _extractValidSuffix(candidate, getBookId);
      if (suffix != null) return suffix;
    }

    return null;
  }

  static String? _extractValidSuffix(
    String candidate,
    String Function(String) getBookId,
  ) {
    final tokenMatches = RegExp(r'\S+').allMatches(candidate).toList();
    for (var i = 1; i < tokenMatches.length; i++) {
      final suffix = candidate.substring(tokenMatches[i].start).trim();
      if (suffix.isEmpty) continue;
      if (parse(suffix, getBookId).isNotEmpty) return suffix;
    }
    return null;
  }

  static String resolveBookId(String rawName) {
    final key = _normalizeBookKey(rawName);
    if (key.isEmpty) return '';

    // Direct canonical keys from API naming.
    if (BibleApiService.englishNames.containsKey(key)) {
      return key;
    }
    return _bookAliasMap[key] ?? '';
  }

  static String _normalizeBookKey(String raw) {
    var value = raw.toLowerCase().trim();
    if (value.isEmpty) return '';

    value = value
        .replaceAll(RegExp(r'[()\[\]{}]'), ' ')
        .replaceAll('.', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .replaceAll(' ', '');

    // Convert roman prefix into numeric prefix (e.g. "iijohn" -> "2john").
    value = value.replaceFirstMapped(RegExp(r'^(iii|ii|i)(?=[a-z])'), (m) {
      final token = m.group(1) ?? '';
      if (token == 'i') return '1';
      if (token == 'ii') return '2';
      if (token == 'iii') return '3';
      return token;
    });

    return value;
  }

  static final Map<String, String> _bookAliasMap = <String, String>{
    // Old Testament
    'genesis': 'Gen',
    'gen': 'Gen',
    'ge': 'Gen',
    'mwanzo': 'Gen',
    'mwa': 'Gen',
    'exodus': 'Exod',
    'exo': 'Exod',
    'exod': 'Exod',
    'kutoka': 'Exod',
    'kut': 'Exod',
    'leviticus': 'Lev',
    'lev': 'Lev',
    'walawi': 'Lev',
    'mamboyawalawi': 'Lev',
    'law': 'Lev',
    'wal': 'Lev',
    'numbers': 'Num',
    'num': 'Num',
    'hesabu': 'Num',
    'hes': 'Num',
    'deuteronomy': 'Deut',
    'deut': 'Deut',
    'kumbukumbu': 'Deut',
    'kum': 'Deut',
    'joshua': 'Josh',
    'josh': 'Josh',
    'yoshua': 'Josh',
    'yos': 'Josh',
    'judges': 'Judg',
    'judg': 'Judg',
    'waamuzi': 'Judg',
    'amu': 'Judg',
    'ruth': 'Ruth',
    'ruthu': 'Ruth',
    'rut': 'Ruth',
    '1samuel': '1Sam',
    '1sam': '1Sam',
    '1samweli': '1Sam',
    '2samuel': '2Sam',
    '2sam': '2Sam',
    '2samweli': '2Sam',
    '1kings': '1Kgs',
    '1kgs': '1Kgs',
    '1wafalme': '1Kgs',
    '2kings': '2Kgs',
    '2kgs': '2Kgs',
    '2wafalme': '2Kgs',
    '1chronicles': '1Chr',
    '1chron': '1Chr',
    '1chro': '1Chr',
    '1ch': '1Chr',
    '1chr': '1Chr',
    '1mamboyanyakati': '1Chr',
    '2chronicles': '2Chr',
    '2chron': '2Chr',
    '2chro': '2Chr',
    '2ch': '2Chr',
    '2chr': '2Chr',
    '2mamboyanyakati': '2Chr',
    'ezra': 'Ezra',
    'neh': 'Neh',
    'nehemiah': 'Neh',
    'nehemia': 'Neh',
    'esther': 'Esth',
    'esth': 'Esth',
    'esta': 'Esth',
    'job': 'Job',
    'ayubu': 'Job',
    'ayu': 'Job',
    'psalm': 'Ps',
    'psalms': 'Ps',
    'ps': 'Ps',
    'psa': 'Ps',
    'zaburi': 'Ps',
    'zab': 'Ps',
    'proverbs': 'Prov',
    'prov': 'Prov',
    'mithali': 'Prov',
    'mit': 'Prov',
    'mthl': 'Prov',
    'ecclesiastes': 'Eccl',
    'eccl': 'Eccl',
    'mhubiri': 'Eccl',
    'mhu': 'Eccl',
    'song': 'Song',
    'songofsolomon': 'Song',
    'wimboulobora': 'Song',
    'wim': 'Song',
    'isaiah': 'Isa',
    'isa': 'Isa',
    'is': 'Isa',
    'isaya': 'Isa',
    'isy': 'Isa',
    'jeremiah': 'Jer',
    'jer': 'Jer',
    'yeremia': 'Jer',
    'yer': 'Jer',
    'lamentations': 'Lam',
    'lam': 'Lam',
    'maombolezo': 'Lam',
    'mao': 'Lam',
    'ezekiel': 'Ezek',
    'ezek': 'Ezek',
    'ezekieli': 'Ezek',
    'eze': 'Ezek',
    'daniel': 'Dan',
    'dan': 'Dan',
    'danieli': 'Dan',
    'dnl': 'Dan',
    'hosea': 'Hos',
    'hos': 'Hos',
    'yoeli': 'Joel',
    'joel': 'Joel',
    'yoe': 'Joel',
    'amos': 'Amos',
    'amosi': 'Amos',
    'obadiah': 'Obad',
    'obad': 'Obad',
    'obadia': 'Obad',
    'oba': 'Obad',
    'jonah': 'Jonah',
    'jona': 'Jonah',
    'yona': 'Jonah',
    'yon': 'Jonah',
    'micah': 'Mic',
    'mic': 'Mic',
    'mika': 'Mic',
    'mik': 'Mic',
    'nahum': 'Nah',
    'nah': 'Nah',
    'nahumu': 'Nah',
    'habakkuk': 'Hab',
    'hab': 'Hab',
    'habakuki': 'Hab',
    'zephaniah': 'Zeph',
    'zeph': 'Zeph',
    'sefania': 'Zeph',
    'sef': 'Zeph',
    'haggai': 'Hag',
    'hag': 'Hag',
    'zekaria': 'Zech',
    'zechariah': 'Zech',
    'zech': 'Zech',
    'zek': 'Zech',
    'malachi': 'Mal',
    'mal': 'Mal',
    'malaki': 'Mal',

    // New Testament
    'matthew': 'Matt',
    'matt': 'Matt',
    'mat': 'Matt',
    'mth': 'Matt',
    'mt': 'Matt',
    'mathayo': 'Matt',
    'math': 'Matt',
    'mark': 'Mark',
    'mk': 'Mark',
    'mr': 'Mark',
    'mrk': 'Mark',
    'marko': 'Mark',
    'mko': 'Mark',
    'mar': 'Mark',
    'luke': 'Luke',
    'luk': 'Luke',
    'lk': 'Luke',
    'lu': 'Luke',
    'luka': 'Luke',
    'john': 'John',
    'jn': 'John',
    'jhn': 'John',
    'joh': 'John',
    'yohana': 'John',
    'yoh': 'John',
    'yn': 'John',
    'acts': 'Acts',
    'act': 'Acts',
    'matendo': 'Acts',
    'mdo': 'Acts',
    'romans': 'Rom',
    'rom': 'Rom',
    'ro': 'Rom',
    'warumi': 'Rom',
    'rum': 'Rom',
    '1corinthians': '1Cor',
    '1cor': '1Cor',
    '1co': '1Cor',
    '1wakorintho': '1Cor',
    '1kor': '1Cor',
    '1wk': '1Cor',
    '2corinthians': '2Cor',
    '2cor': '2Cor',
    '2co': '2Cor',
    '2wakorintho': '2Cor',
    '2kor': '2Cor',
    '2wk': '2Cor',
    'galatians': 'Gal',
    'gal': 'Gal',
    'wagalatia': 'Gal',
    'ephesians': 'Eph',
    'eph': 'Eph',
    'waefeso': 'Eph',
    'efe': 'Eph',
    'philippians': 'Phil',
    'phil': 'Phil',
    'php': 'Phil',
    'wafilipi': 'Phil',
    'fil': 'Phil',
    'flp': 'Phil',
    'colossians': 'Col',
    'col': 'Col',
    'wakolosai': 'Col',
    'kol': 'Col',
    '1thessalonians': '1Thess',
    '1thess': '1Thess',
    '1thes': '1Thess',
    '1th': '1Thess',
    '1wathesalonike': '1Thess',
    '1the': '1Thess',
    '2thessalonians': '2Thess',
    '2thess': '2Thess',
    '2thes': '2Thess',
    '2th': '2Thess',
    '2wathesalonike': '2Thess',
    '2the': '2Thess',
    '1timothy': '1Tim',
    '1tim': '1Tim',
    '1ti': '1Tim',
    '1timotheo': '1Tim',
    '2timothy': '2Tim',
    '2tim': '2Tim',
    '2ti': '2Tim',
    '2timotheo': '2Tim',
    'titus': 'Titus',
    'tito': 'Titus',
    'tit': 'Titus',
    'philemon': 'Phlm',
    'philemoni': 'Phlm',
    'phlm': 'Phlm',
    'phm': 'Phlm',
    'filemoni': 'Phlm',
    'filemon': 'Phlm',
    'filimoni': 'Phlm',
    'flm': 'Phlm',
    'film': 'Phlm',
    'hebrews': 'Heb',
    'heb': 'Heb',
    'waebrania': 'Heb',
    'ebr': 'Heb',
    'james': 'Jas',
    'jas': 'Jas',
    'yakobo': 'Jas',
    'yak': 'Jas',
    '1peter': '1Pet',
    '1pet': '1Pet',
    '1pe': '1Pet',
    '1petro': '1Pet',
    '1ptr': '1Pet',
    '2peter': '2Pet',
    '2pet': '2Pet',
    '2pe': '2Pet',
    '2petro': '2Pet',
    '2ptr': '2Pet',
    '1john': '1John',
    '1jn': '1John',
    '1jo': '1John',
    '1yohana': '1John',
    '1yoh': '1John',
    '2john': '2John',
    '2jn': '2John',
    '2jo': '2John',
    '2yohana': '2John',
    '2yoh': '2John',
    '3john': '3John',
    '3jn': '3John',
    '3jo': '3John',
    '3yohana': '3John',
    '3yoh': '3John',
    'jude': 'Jude',
    'jud': 'Jude',
    'yuda': 'Jude',
    'yud': 'Jude',
    'revelation': 'Rev',
    'rev': 'Rev',
    're': 'Rev',
    'ufunuo': 'Rev',
    'ufu': 'Rev',
    'ufn': 'Rev',
  };

  static const Set<String> _singleChapterBooks = {
    'Obad',
    'Phlm',
    '2John',
    '3John',
    'Jude',
  };

  static Set<int> expandVerseString(String verseString) {
    final targets = <int>{};
    final normalized = verseString
        .replaceAll('–', '-')
        .replaceAll('—', '-')
        .trim();
    if (normalized.isEmpty) return targets;

    for (final rawSegment in normalized.split(',')) {
      final segment = rawSegment.trim();
      if (segment.isEmpty) continue;

      final rangeParts = segment.split('-').map((e) => e.trim()).toList();
      if (rangeParts.length == 2) {
        final start = int.tryParse(rangeParts[0]) ?? 0;
        final end = int.tryParse(rangeParts[1]) ?? 0;
        if (start > 0 && end > 0) {
          final lower = start < end ? start : end;
          final upper = start > end ? start : end;
          for (int i = lower; i <= upper; i++) {
            targets.add(i);
          }
        }
        continue;
      }

      final value = int.tryParse(segment) ?? 0;
      if (value > 0) {
        targets.add(value);
      }
    }

    return targets;
  }
}
