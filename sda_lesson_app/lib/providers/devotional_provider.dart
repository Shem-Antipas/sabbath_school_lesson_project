import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import '../services/egw_api_service.dart';

// --- DATA MODEL ---
class DevotionalReading {
  final int month;
  final int day;
  final String title;
  final String verse;
  final String verseRef;
  final String egwRef;
  final String content; // Stores the Chapter ID initially
  

  DevotionalReading({
    required this.month,
    required this.day,
    required this.title,
    required this.verse,
    required this.verseRef,
    required this.content,
    this.egwRef = ""
  });
}

// --- PROVIDER ---
final devotionalContentProvider = FutureProvider.family<List<DevotionalReading>, String>((ref, bookId) async {
  final apiService = EgwApiService();
  
  List<dynamic> toc = [];

  // 🚀 OFFLINE FIX 1: Check Hive Cache for the Table of Contents first!
  try {
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final String tocKey = 'toc_list_$bookId';

    if (cacheBox.containsKey(tocKey)) {
      final String cachedTocString = cacheBox.get(tocKey);
      toc = jsonDecode(cachedTocString);
      // print("✅ Loaded TOC from Offline Cache for Book: $bookId");
    } else {
      // 🌐 Fallback to Internet if not downloaded yet
      toc = await apiService.fetchTableOfContents(bookId);
    }
  } catch (e) {
    // If Hive fails for any reason, try the internet
    toc = await apiService.fetchTableOfContents(bookId);
  }

  // If we STILL have no TOC (no internet and no cache), throw an error so the UI handles it
  if (toc.isEmpty) {
    throw Exception("You are offline. Please connect to the internet to download this book.");
  }

  List<DevotionalReading> readings = [];
  
  final daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  final monthNames = [
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December"
  ];
  
  int currentMonthIndex = 0; // 0 = Jan
  int currentDay = 1;

  for (var item in toc) {
    String title = (item['title'] ?? "").toString().trim();
    String lowerTitle = title.toLowerCase();

    // 🛑 1. SKIP NON-CONTENT ITEMS (Headers, Prefaces)
    if (monthNames.contains(title) || 
        lowerTitle.contains("preface") || 
        lowerTitle.contains("foreword") ||
        lowerTitle.contains("introduction") ||
        lowerTitle == "contents") {
      continue;
    }

    // 🔄 2. SMART SYNC (Fixes the Calendar Mismatch)
    // If title is "March 1...", force calendar to March 1.
    for (int m = 0; m < monthNames.length; m++) {
      String mName = monthNames[m];
      RegExp dateRegex = RegExp("$mName\\s+(\\d{1,2})\\b", caseSensitive: false);
      final match = dateRegex.firstMatch(title);
      if (match != null) {
        currentMonthIndex = m;
        currentDay = int.parse(match.group(1)!);
        break;
      }
    }

    // 🔑 3. ID EXTRACTION (The Fix for "0" Content)
    // We must check 'para_id' because many devotionals hide the ID there (e.g., "1227.45")
    int chapterId = 0;
    
    if (item['id'] != null) {
      chapterId = int.tryParse(item['id'].toString()) ?? 0;
    } 
    
    // Check para_id (The Smoking Gun Fix)
    if (chapterId == 0 && item['para_id'] != null) {
       String pId = item['para_id'].toString();
       if (pId.contains('.')) {
         // "1227.45" -> 45
         chapterId = int.tryParse(pId.split('.')[1]) ?? 0;
       } else {
         chapterId = int.tryParse(pId) ?? 0;
       }
    }
    
    if (chapterId == 0 && item['chapter_id'] != null) {
       chapterId = int.tryParse(item['chapter_id'].toString()) ?? 0;
    }

    // Add valid reading
    readings.add(DevotionalReading(
      month: currentMonthIndex + 1,
      day: currentDay,
      title: title,
      verse: "", 
      verseRef: "",
      content: chapterId.toString(), // Store ID to fetch later
    ));

    // Advance Calendar
    currentDay++;
    if (currentDay > daysInMonth[currentMonthIndex]) {
      currentDay = 1;
      currentMonthIndex++;
      if (currentMonthIndex > 11) currentMonthIndex = 0;
    }
  }

  return readings;
});