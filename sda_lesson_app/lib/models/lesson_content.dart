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
  final String? additionalReading;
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
    this.additionalReading,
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
        return url != null &&
            (url.startsWith('http://') || url.startsWith('https://'));
      }

      if (!isValidUrl(foundPdf)) {
        foundPdf = null; // Reset if it was just an ID

        // Check src (usually the best bet)
        if (isValidUrl(json['src'])) {
          foundPdf = json['src'];
        } else if (isValidUrl(json['target'])) {
          foundPdf = json['target'];
        } else {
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
      if (!isValidUrl(foundPdf)) {
        foundPdf = null;
      }

      if (foundPdf != null) {
        debugPrint("📄 Valid PDF URL found: $foundPdf");
      }

      // ======================================================
      // 2. CONTENT SEARCH
      // ======================================================
      String? foundContent = getString('content');
      if (foundContent == null || foundContent.isEmpty) {
        foundContent = getString('markdown');
        foundContent ??= getString('description');
        foundContent ??= getString('story');
        foundContent ??= getString('body');
        foundContent ??= getString('text');
        foundContent ??= getString('introduction'); // Common in Intro lessons
      }
      final explicitAdditionalReading = getString('additionalReading');
      final additionalReading =
          _nonEmptyHtml(explicitAdditionalReading) ??
          extractAdditionalReadingHtml(foundContent);
      foundContent = stripAdditionalReadingHtml(foundContent);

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

      if (daysVal is List && daysVal.isNotEmpty) {
        rawList = daysVal;
      } else if (childVal is List && childVal.isNotEmpty) {
        rawList = childVal;
      } else if (sectVal is List && sectVal.isNotEmpty) {
        rawList = sectVal;
      } else if (pagesVal is List && pagesVal.isNotEmpty) {
        rawList = pagesVal;
      } else if (itemsVal is List && itemsVal.isNotEmpty) {
        rawList = itemsVal;
      }

      if (rawList != null) {
        calculatedDays = rawList.map((e) => Day.fromJson(e)).toList();
      }

      // ✅ CRITICAL FIX: "Single Day" / "Flat Lesson" Fallback
      // If no list was found, but we have text content, create a synthetic Day.
      // This fixes "No days found" for Beginner/Primary intro lessons.
      if (calculatedDays.isEmpty &&
          foundContent != null &&
          foundContent.isNotEmpty) {
        debugPrint(
          "⚠️ No days list found, but content exists. Creating synthetic Day.",
        );
        calculatedDays = [
          Day(
            id: getString('id') ?? '1',
            index: getString('index') ?? getString('id') ?? '1',
            title: getString('title') ?? 'Read',
            date: getString('date') ?? '',
            content: foundContent,
            additionalReading: additionalReading,
            bible: [],
          ),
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
        additionalReading: additionalReading,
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
    'additionalReading': additionalReading,
  };
}

class Day {
  final String id;
  final String index;
  final String title;
  final String date;
  final String content;
  final String? additionalReading;
  final List<BibleVerse>? bible;

  Day({
    required this.id,
    required this.index,
    required this.title,
    required this.date,
    required this.content,
    this.additionalReading,
    required this.bible,
  });

  factory Day.fromJson(Map<String, dynamic> json) {
    String extractContent() {
      if (json['content'] != null) return json['content'].toString();
      if (json['description'] != null) return json['description'].toString();
      if (json['text'] != null) return json['text'].toString();
      if (json['story'] != null) {
        return json['story'].toString(); // Catch stories
      }
      return "";
    }

    final rawContent = extractContent();
    final explicitAdditionalReading = json['additionalReading']?.toString();
    final additionalReading =
        _nonEmptyHtml(explicitAdditionalReading) ??
        extractAdditionalReadingHtml(rawContent);

    return Day(
      id: json['id']?.toString() ?? json['index']?.toString() ?? '',
      index: json['index']?.toString() ?? '',
      title: json['title'] ?? 'Section',
      date: json['date'] ?? '',
      content: stripAdditionalReadingHtml(rawContent) ?? '',
      additionalReading: additionalReading,
      bible: (json['bible'] as List?)
          ?.map((v) => BibleVerse.fromJson(v))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'index': index,
    'title': title,
    'date': date,
    'content': content,
    'additionalReading': additionalReading,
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

String? extractAdditionalReadingHtml(String? html) {
  if (html == null || html.trim().isEmpty) return null;
  final outer = _extractDivByClass(html, 'ss-donation-appeal');
  if (outer == null) return null;

  final textBlock = _extractDivByClass(outer, 'ss-donation-appeal-text');
  final selected = _innerHtml(textBlock ?? outer)
      .replaceAll(
        RegExp(r'<p>\s*Supplemental EGW Notes\s*</p>', caseSensitive: false),
        '',
      )
      .replaceAll(
        RegExp(
          r'''<div[^>]*class=["'][^"']*ss-donation-appeal-image[^"']*["'][^>]*>.*?</div>''',
          caseSensitive: false,
          dotAll: true,
        ),
        '',
      )
      .trim();

  if (selected.isEmpty) return null;
  return selected;
}

String? _nonEmptyHtml(String? value) {
  final trimmed = value?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  return trimmed;
}

String? stripAdditionalReadingHtml(String? html) {
  if (html == null) return null;
  final range = _findDivByClassRange(html, 'ss-donation-appeal');
  if (range == null) return html;

  var start = range.start;
  final before = html.substring(0, start);
  final trailingHr = RegExp(
    r'<hr\s*/?>\s*$',
    caseSensitive: false,
    dotAll: true,
  ).firstMatch(before);
  if (trailingHr != null) {
    start = trailingHr.start;
  }

  return (html.substring(0, start) + html.substring(range.end)).trim();
}

String? _extractDivByClass(String html, String className) {
  final range = _findDivByClassRange(html, className);
  if (range == null) return null;
  return html.substring(range.start, range.end);
}

String _innerHtml(String html) {
  final openEnd = html.indexOf('>');
  final closeStart = html.toLowerCase().lastIndexOf('</div>');
  if (openEnd < 0 || closeStart <= openEnd) return html;
  return html.substring(openEnd + 1, closeStart).trim();
}

_HtmlRange? _findDivByClassRange(String html, String className) {
  final classMatch = RegExp(
    "class\\s*=\\s*[\"'][^\"']*${RegExp.escape(className)}[^\"']*[\"']",
    caseSensitive: false,
  ).firstMatch(html);
  if (classMatch == null) return null;

  final start = html.toLowerCase().lastIndexOf('<div', classMatch.start);
  if (start < 0) return null;

  final divTags = RegExp(r'</?div\b[^>]*>', caseSensitive: false);
  var depth = 0;
  for (final match in divTags.allMatches(html, start)) {
    final tag = match.group(0)?.toLowerCase() ?? '';
    if (tag.startsWith('</div')) {
      depth--;
      if (depth == 0) {
        return _HtmlRange(start, match.end);
      }
    } else {
      depth++;
    }
  }

  return null;
}

class _HtmlRange {
  final int start;
  final int end;

  const _HtmlRange(this.start, this.end);
}
