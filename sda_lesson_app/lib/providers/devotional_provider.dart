import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/egw_api_service.dart';

// --- DATA MODEL ---
class DevotionalReading {
  final int month;
  final int day;
  final String title;
  final String verse;
  final String verseRef;
  final String content;

  DevotionalReading({
    required this.month,
    required this.day,
    required this.title,
    required this.verse,
    required this.verseRef,
    required this.content,
  });
}

// --- PROVIDER ---
final devotionalContentProvider = FutureProvider.family<List<DevotionalReading>, String>((ref, bookId) async {
  final apiService = EgwApiService();
  
  // 1. Fetch the Table of Contents (TOC) for this book
  final toc = await apiService.fetchTableOfContents(bookId);

  // 2. Filter for actual daily readings
  // Devotionals usually have 365 chapters. We skip Prefaces/Indexes.
  // We assume chapters with valid numbers (1-365) are the readings.
  // Or, simply exclude known non-content types.
  
  List<dynamic> validChapters = [];
  
  for (var item in toc) {
    // Basic filter: Check if it has a 'chapter_id' or 'id'
    // and ideally isn't a "Preface"
    String title = item['title'] ?? "";
    if (!title.toLowerCase().contains("preface") && 
        !title.toLowerCase().contains("foreword") &&
        !title.toLowerCase().contains("contents")) {
      validChapters.add(item);
    }
  }

  // 3. Map Chapters to Calendar (Jan 1 to Dec 31)
  List<DevotionalReading> readings = [];
  
  // Standard non-leap year days per month
  final daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  
  int currentMonthIndex = 0; // 0 = Jan
  int currentDay = 1;

  // We process up to 365 chapters. 
  // If the book has more, they might be appendixes.
  // If fewer, the loop stops early.
  int limit = validChapters.length > 365 ? 365 : validChapters.length;

  for (int i = 0; i < limit; i++) {
    final chapterMeta = validChapters[i];
    
    // Determine the ID to fetch content
    int chapterId = 0;
    if (chapterMeta['id'] != null) {
      chapterId = int.tryParse(chapterMeta['id'].toString()) ?? 0;
    } else if (chapterMeta['chapter_id'] != null) {
       chapterId = int.tryParse(chapterMeta['chapter_id'].toString()) ?? 0;
    }

    // Lazy Fetching Note:
    // Ideally, we don't fetch full text for ALL 365 days at once (too slow).
    // For the "List Screen", we only need Titles.
    // We will fetch the full TEXT only when the user clicks "Read".
    // BUT, your current UI expects all data. 
    // To make the list load fast, we will populate the content with a placeholder
    // and modify the Reader to fetch the specific chapter text if missing.
    
    // However, to keep it simple for now and match your structure:
    // We will create the Reading object. The Reader Screen is responsible 
    // for fetching the actual HTML content if it's large.
    
    readings.add(DevotionalReading(
      month: currentMonthIndex + 1, // 1-12
      day: currentDay,
      title: chapterMeta['title'] ?? "Daily Reading",
      verse: "", // API TOC doesn't usually have the verse snippet
      verseRef: "",
      content: chapterId.toString(), // STORE ID HERE TO FETCH LATER
    ));

    // Advance Calendar
    currentDay++;
    if (currentDay > daysInMonth[currentMonthIndex]) {
      currentDay = 1;
      currentMonthIndex++;
      if (currentMonthIndex > 11) break; // End of year
    }
  }

  return readings;
});

// --- UPDATED READER LOGIC ---
// You need a separate provider or logic in the Reader Screen to fetch 
// the single chapter text using the 'content' (which is now the chapterID).