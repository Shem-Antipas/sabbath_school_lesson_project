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
    this.egwRef = "",
  });
}

bool _isNonContentTocItem(String title) {
  const monthNames = [
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
  ];
  final lowerTitle = title.toLowerCase();
  return monthNames.contains(title) ||
      lowerTitle.contains("preface") ||
      lowerTitle.contains("foreword") ||
      lowerTitle.contains("introduction") ||
      lowerTitle == "contents";
}

List<Map<String, dynamic>> _flattenTocEntries(List<dynamic> source) {
  final List<Map<String, dynamic>> flat = [];
  final Set<String> seen = {};

  void visit(dynamic node) {
    if (node is! Map) return;
    final item = Map<String, dynamic>.from(node);
    final title = (item['title'] ?? "").toString().trim();
    final hasAnyId =
        item['id'] != null ||
        item['para_id'] != null ||
        item['chapter_id'] != null;
    final looksLikeTocNode = title.isNotEmpty || hasAnyId;

    if (looksLikeTocNode) {
      final key =
          "$title|${item['id'] ?? ''}|${item['para_id'] ?? ''}|${item['chapter_id'] ?? ''}";
      if (!seen.contains(key)) {
        seen.add(key);
        flat.add(item);
      }
    }

    for (final value in item.values) {
      if (value is Map) {
        visit(value);
      } else if (value is List) {
        for (final child in value) {
          visit(child);
        }
      }
    }
  }

  for (final entry in source) {
    visit(entry);
  }
  return flat;
}

int _extractChapterId(Map<String, dynamic> item) {
  int parseInt(dynamic value) => int.tryParse((value ?? '').toString()) ?? 0;

  int chapterId = parseInt(item['id']);
  if (chapterId > 0) return chapterId;

  chapterId = parseInt(item['chapter_id']);
  if (chapterId > 0) return chapterId;

  final paraId = (item['para_id'] ?? '').toString();
  if (paraId.isNotEmpty) {
    final tokens = RegExp(r'\d+')
        .allMatches(paraId)
        .map((m) => int.tryParse(m.group(0) ?? '') ?? 0)
        .where((n) => n > 0)
        .toList();
    if (tokens.isNotEmpty) return tokens.last;
  }

  final pathLike =
      (item['path'] ?? item['url'] ?? item['href'] ?? item['link'] ?? '')
          .toString();
  if (pathLike.isNotEmpty) {
    final chapterMatch = RegExp(r'/chapter/(\d+)').firstMatch(pathLike);
    if (chapterMatch != null) {
      final byPath = int.tryParse(chapterMatch.group(1) ?? '') ?? 0;
      if (byPath > 0) return byPath;
    }
    final trailingNumber = RegExp(r'(\d+)(?:\D*)$').firstMatch(pathLike);
    if (trailingNumber != null) {
      final byTrailing = int.tryParse(trailingNumber.group(1) ?? '') ?? 0;
      if (byTrailing > 0) return byTrailing;
    }
  }

  return 0;
}

int _countContentItems(List<dynamic> toc) {
  final flatToc = _flattenTocEntries(toc);
  int count = 0;
  for (final item in flatToc) {
    final title = (item['title'] ?? "").toString().trim();
    if (_isNonContentTocItem(title)) continue;
    if (_extractChapterId(item) <= 0) continue;
    count++;
  }
  return count;
}

bool _isLikelyCompleteDevotionalToc(List<dynamic> toc) {
  // Daily devotionals should be close to a full year.
  return _countContentItems(toc) >= 300;
}

({int monthIndex, int day})? _extractMonthDayFromTitle(
  String title,
  List<String> monthNames,
) {
  for (int m = 0; m < monthNames.length; m++) {
    final month = monthNames[m];
    final match = RegExp(
      "$month\\s+(\\d{1,2})\\b",
      caseSensitive: false,
    ).firstMatch(title);
    if (match != null) {
      final day = int.tryParse(match.group(1) ?? '');
      if (day != null && day > 0) {
        return (monthIndex: m, day: day);
      }
    }
  }
  return null;
}

int _scoreReadingTitle(String title, int monthIndex, int day) {
  final normalized = title.toLowerCase().trim();
  const monthNames = [
    "january",
    "february",
    "march",
    "april",
    "may",
    "june",
    "july",
    "august",
    "september",
    "october",
    "november",
    "december",
  ];

  final month = monthNames[monthIndex];
  int score = 0;
  if (RegExp("$month\\s+$day\\b", caseSensitive: false).hasMatch(normalized)) {
    score += 4;
  }
  if (normalized.contains(", $month $day")) {
    score += 2;
  }
  if (normalized.startsWith("$month-") ||
      normalized.startsWith("$month—") ||
      normalized.startsWith("$month ")) {
    score -= 2;
  }
  score += (title.length / 40).floor();
  return score;
}

DevotionalReading _choosePreferredReading(
  DevotionalReading current,
  DevotionalReading incoming,
  int monthIndex,
  int day,
) {
  final currentScore = _scoreReadingTitle(current.title, monthIndex, day);
  final incomingScore = _scoreReadingTitle(incoming.title, monthIndex, day);
  if (incomingScore > currentScore) return incoming;

  final currentChapter = int.tryParse(current.content) ?? 0;
  final incomingChapter = int.tryParse(incoming.content) ?? 0;
  if (incomingScore == currentScore && incomingChapter > currentChapter) {
    return incoming;
  }
  return current;
}

// --- PROVIDER ---
final devotionalContentProvider = FutureProvider.family<List<DevotionalReading>, String>((
  ref,
  bookId,
) async {
  final apiService = EgwApiService();

  List<dynamic> toc = [];

  // 🚀 OFFLINE FIX 1: Check Hive Cache for the Table of Contents first!
  try {
    final Box cacheBox = await Hive.openBox('devotionals_cache');
    final String tocKey = 'toc_list_$bookId';

    if (cacheBox.containsKey(tocKey)) {
      final dynamic cachedRaw = cacheBox.get(tocKey);
      if (cachedRaw is String) {
        toc = jsonDecode(cachedRaw);
      } else if (cachedRaw is List) {
        toc = cachedRaw;
      }

      // If cached TOC looks truncated, try refreshing from API.
      if (!_isLikelyCompleteDevotionalToc(toc)) {
        try {
          final refreshed = await apiService.fetchTableOfContents(bookId);
          if (_isLikelyCompleteDevotionalToc(refreshed) ||
              refreshed.length > toc.length) {
            toc = refreshed;
            await cacheBox.put(tocKey, jsonEncode(refreshed));
          }
        } catch (_) {
          // Keep cached TOC if refresh fails.
        }
      }
    } else {
      // 🌐 Fallback to Internet if not downloaded yet
      toc = await apiService.fetchTableOfContents(bookId);
      if (toc.isNotEmpty) {
        await cacheBox.put(tocKey, jsonEncode(toc));
      }
    }
  } catch (e) {
    // If Hive fails for any reason, try the internet
    toc = await apiService.fetchTableOfContents(bookId);
  }

  // If we STILL have no TOC (no internet and no cache), throw an error so the UI handles it
  if (toc.isEmpty) {
    throw Exception(
      "You are offline. Please connect to the internet to download this book.",
    );
  }

  // Normalize TOC shape so nested chapter structures are not dropped.
  final List<Map<String, dynamic>> flatToc = _flattenTocEntries(toc);

  final Map<String, DevotionalReading> readingsByDate = {};

  final daysInMonth = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  final monthNames = [
    "January",
    "February",
    "March",
    "April",
    "May",
    "June",
    "July",
    "August",
    "September",
    "October",
    "November",
    "December",
  ];

  int currentMonthIndex = 0; // 0 = Jan
  int currentDay = 1;

  for (final item in flatToc) {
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
    final explicitDate = _extractMonthDayFromTitle(title, monthNames);
    if (explicitDate != null) {
      currentMonthIndex = explicitDate.monthIndex;
      currentDay = explicitDate.day;
    }

    // 🔑 3. ID EXTRACTION
    final chapterId = _extractChapterId(item);
    if (chapterId <= 0) {
      // Skip unresolved TOC nodes so "day 1" does not appear as a blank topic-only page.
      continue;
    }

    // Add valid reading (de-duped by month/day so duplicate "Day 1" TOC rows don't survive)
    final reading = DevotionalReading(
      month: currentMonthIndex + 1,
      day: currentDay,
      title: title,
      verse: "",
      verseRef: "",
      content: chapterId.toString(), // Store ID to fetch later
    );
    final key = "${reading.month}-${reading.day}";
    if (readingsByDate.containsKey(key)) {
      final current = readingsByDate[key]!;
      readingsByDate[key] = _choosePreferredReading(
        current,
        reading,
        currentMonthIndex,
        currentDay,
      );
    } else {
      readingsByDate[key] = reading;
    }

    // Advance Calendar
    currentDay++;
    if (currentDay > daysInMonth[currentMonthIndex]) {
      currentDay = 1;
      currentMonthIndex++;
      if (currentMonthIndex > 11) currentMonthIndex = 0;
    }
  }

  final readings = readingsByDate.values.toList()
    ..sort((a, b) {
      final monthCompare = a.month.compareTo(b.month);
      if (monthCompare != 0) return monthCompare;
      return a.day.compareTo(b.day);
    });

  return readings;
});
