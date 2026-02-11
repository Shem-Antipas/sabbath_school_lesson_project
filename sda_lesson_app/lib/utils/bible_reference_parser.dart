import 'package:flutter/foundation.dart';
import '../services/bible_api_service.dart';

class BibleReferenceParser {
  static Map<String, dynamic> parse(String ref, String Function(String) getBookId) {
    try {
      String clean = ref.trim();
      
      // 1. Find the FIRST digit to separate Book from Numbers
      // This ensures "2 Timothy" or "1 Cor" isn't split at the space
      final int firstDigitIndex = clean.indexOf(RegExp(r'\d'));
      if (firstDigitIndex == -1) return {};

      String bookName = clean.substring(0, firstDigitIndex).trim();
      String location = clean.substring(firstDigitIndex).trim(); // e.g., "4:21, 13"
      
      String bookId = getBookId(bookName);
      int chapter = 1;
      String verseString = "";

      // 2. Identify Chapter using the "Colon Anchor"
      // If "4:21, 13", chapter is strictly 4.
      if (location.contains(':')) {
        List<String> segments = location.split(':');
        chapter = int.tryParse(segments[0].trim()) ?? 1;
        verseString = segments.length > 1 ? segments[1].trim() : "";
      } else {
        // Handle Single-Chapter Books (Philemon 10) or Chapter-only refs
        const singleChapter = ['Phm', 'Jude', '2John', '3John', 'Obad', 'Philemon'];
        if (singleChapter.contains(bookId)) {
          chapter = 1;
          verseString = location; 
        } else {
          chapter = int.tryParse(location) ?? 1;
          verseString = "";
        }
      }

      String fullName = BibleApiService.englishNames[bookId] ?? bookName;

      return {
        'bookId': bookId,
        'chapter': chapter,
        'verseString': verseString, // e.g., "21, 13"
        'fullName': fullName
      };
    } catch (e) {
      debugPrint("Parsing error: $e");
      return {};
    }
  }

  static Set<int> expandVerseString(String verseString) {
  Set<int> targets = {};
  // Split by comma first for lists like "9-11, 15"
  for (var segment in verseString.split(',')) {
    final dashPattern = RegExp(r'[–\-_]'); // Matches all types of dashes
    if (segment.contains(dashPattern)) {
      List<String> rangeParts = segment.split(dashPattern);
      int start = int.tryParse(rangeParts[0].trim()) ?? 0;
      int end = int.tryParse(rangeParts[1].trim()) ?? 0;
      
      // The Loop: ensures all verses in the range are captured
      for (int i = start; i <= end; i++) {
        targets.add(i);
      }
    } else {
      targets.add(int.tryParse(segment.trim()) ?? 0);
    }
  }
  return targets;
}
}