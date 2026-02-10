import 'package:flutter/foundation.dart';
import '../models/lesson.dart';

class LessonContent {
  final Lesson? lesson;
  final List<Day>? days;
  final String? id;
  final String? title;
  final String? subtitle;
  final String? date;
  final String? content;
  final String? index;
  final String? cover;
  final String? pdf;

  LessonContent({
    this.lesson,
    this.days,
    this.id,
    this.title,
    this.subtitle,
    this.date,
    this.content,
    this.index,
    this.cover,
    this.pdf,
  });

  factory LessonContent.fromJson(Map<String, dynamic> json) {
    try {
      // ✅ HELPER: Check root AND nested 'lesson' object
      dynamic getVal(String key) {
        if (json[key] != null) return json[key];
        if (json['lesson'] != null && (json['lesson'] as Map)[key] != null) {
          return json['lesson'][key];
        }
        return null;
      }

      String? getString(String key) {
        final val = getVal(key);
        return val?.toString();
      }

      // ======================================================
      // 1. PDF SEARCH (STRICT MODE)
      // ======================================================
      String? foundPdf = getString('pdf');
      
      // Helper to validate URL
      bool isValidUrl(String? url) {
        return url != null && (url.startsWith('http://') || url.startsWith('https://'));
      }

      if (!isValidUrl(foundPdf)) {
        foundPdf = null; // Reset if it was just an ID

        // Check src (usually the best bet)
        if (isValidUrl(json['src'])) foundPdf = json['src'];
        
        // Check target (only if it is a URL)
        else if (isValidUrl(json['target'])) foundPdf = json['target'];
        
        else {
          final pdfs = getVal('pdfs');
          if (pdfs is List && pdfs.isNotEmpty) {
            for (var p in pdfs) {
              // Iterate to find the first valid URL
              String? potentialUrl = p['src'] ?? p['url'] ?? p['target'];
              if (isValidUrl(potentialUrl)) {
                foundPdf = potentialUrl;
                break; 
              }
            }
          }
        }
      }
      
      // Final sanity check: If we still just have an ID, kill it.
      if (!isValidUrl(foundPdf)) foundPdf = null;
      
      if (foundPdf != null) {
        debugPrint("📄 Valid PDF URL found: $foundPdf");
      }

      // ======================================================
      // 2. CONTENT SEARCH
      // ======================================================
      String? foundContent = getString('content');
      if (foundContent == null || foundContent.isEmpty) {
        foundContent = getString('markdown'); 
        if (foundContent == null) foundContent = getString('description');
        if (foundContent == null) foundContent = getString('story'); 
        if (foundContent == null) foundContent = getString('body');
        if (foundContent == null) foundContent = getString('text');
        if (foundContent == null) foundContent = getString('introduction'); // Common in Intro lessons
      }

      // ======================================================
      // 3. DAYS / SECTIONS SEARCH (WITH FALLBACK)
      // ======================================================
      List<Day> calculatedDays = [];
      List<dynamic>? rawList;
      
      final daysVal = getVal('days');
      final childVal = getVal('children');
      final sectVal = getVal('sections');
      final pagesVal = getVal('pages'); // Common in Beginner
      final itemsVal = getVal('items');

      if (daysVal is List && daysVal.isNotEmpty) rawList = daysVal;
      else if (childVal is List && childVal.isNotEmpty) rawList = childVal;
      else if (sectVal is List && sectVal.isNotEmpty) rawList = sectVal;
      else if (pagesVal is List && pagesVal.isNotEmpty) rawList = pagesVal;
      else if (itemsVal is List && itemsVal.isNotEmpty) rawList = itemsVal;

      if (rawList != null) {
        calculatedDays = rawList.map((e) => Day.fromJson(e)).toList();
      } 
      
      // ✅ CRITICAL FIX: "Single Day" / "Flat Lesson" Fallback
      // If no list was found, but we have text content, create a synthetic Day.
      // This fixes "No days found" for Beginner/Primary intro lessons.
      if (calculatedDays.isEmpty && foundContent != null && foundContent.isNotEmpty) {
        debugPrint("⚠️ No days list found, but content exists. Creating synthetic Day.");
        calculatedDays = [
          Day(
            id: getString('id') ?? '1',
            index: '1',
            title: getString('title') ?? 'Read',
            date: getString('date') ?? '',
            content: foundContent,
            bible: []
          )
        ];
      }

      // 4. METADATA
      return LessonContent(
        lesson: json['lesson'] != null ? Lesson.fromJson(json['lesson']) : null,
        days: calculatedDays,
        id: getString('id'),
        title: getString('title'),
        subtitle: getString('subtitle'),
        date: getString('date'),
        content: foundContent,
        index: getString('index'),
        cover: getString('cover'),
        pdf: foundPdf,
      );
    } catch (e, stack) {
      debugPrint("❌ JSON PARSING ERROR: $e");
      debugPrint(stack.toString());
      return LessonContent(title: "Error loading", days: []);
    }
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'subtitle': subtitle,
    'date': date,
    'index': index,
    'cover': cover,
    'pdf': pdf,
    'days': days?.map((d) => d.toJson()).toList(),
    'content': content,
  };
}

class Day {
  final String id;
  final String index;
  final String title;
  final String date;
  final String content;
  final List<BibleVerse>? bible;

  Day({
    required this.id,
    required this.index,
    required this.title,
    required this.date,
    required this.content,
    required this.bible,
  });

  factory Day.fromJson(Map<String, dynamic> json) {
    String extractContent() {
      if (json['content'] != null) return json['content'].toString();
      if (json['description'] != null) return json['description'].toString();
      if (json['text'] != null) return json['text'].toString();
      if (json['story'] != null) return json['story'].toString(); // Catch stories
      return "";
    }

    return Day(
      id: json['id']?.toString() ?? json['index']?.toString() ?? '',
      index: json['index']?.toString() ?? '',
      title: json['title'] ?? 'Section',
      date: json['date'] ?? '',
      content: extractContent(),
      bible: (json['bible'] as List?)?.map((v) => BibleVerse.fromJson(v)).toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'index': index,
    'title': title,
    'date': date,
    'content': content,
    'bible': bible?.map((v) => v.toJson()).toList(),
  };
}

class BibleVerse {
  final String name;
  final String content;

  BibleVerse({required this.name, required this.content});

  factory BibleVerse.fromJson(Map<String, dynamic> json) =>
      BibleVerse(name: json['name'] ?? '', content: json['content'] ?? '');
      
  Map<String, dynamic> toJson() => {'name': name, 'content': content};
}