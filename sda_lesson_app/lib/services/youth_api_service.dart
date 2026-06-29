import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:math' as math;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/lesson_content.dart';
import '../models/quarterly.dart';
import '../models/lesson.dart';

// ✅ Provider definition
final youthApiProvider = Provider((ref) => YouthApiService());

class YouthApiService {
  final Dio _dio = Dio();
  // Base endpoint for the V2 API
  static const String _baseUrl = 'https://sabbath-school.adventech.io/api/v2';
  static const String _v1BaseUrl = 'https://sabbath-school.adventech.io/api/v1';
  static const String _webBase = 'https://sabbath-school.adventech.io';
  static final Map<String, List<Lesson>> _runtimeLessonsListCache =
      <String, List<Lesson>>{};
  static const String _lessonsListCachePrefix = 'youth_lessons_list_cache_';

  // 1. FETCH QUARTERLIES
  Future<List<Quarterly>> getQuarterlies(String lang, String type) async {
    try {
      final url = '$_baseUrl/$lang/quarterlies/index.json';
      log("👶 Fetching Youth Quarterlies: $url");

      final response = await _dio.get(url);
      var rawData = response.data;
      if (rawData is String) rawData = json.decode(rawData);

      List<dynamic> allQuarterlies = [];
      if (rawData is Map && rawData.containsKey('quarterlies')) {
        allQuarterlies = rawData['quarterlies'];
      } else if (rawData is List) {
        allQuarterlies = rawData;
      }

      return allQuarterlies
          .where((q) {
            final id = q['index'] ?? q['id'];
            return id.toString().endsWith(type);
          })
          .map((e) => Quarterly.fromJson(e))
          .toList();
    } catch (e) {
      log("❌ Error fetching youth quarterlies: $e");
      throw Exception('Failed to load $type lessons');
    }
  }

  // 2. FETCH LESSONS
  Future<List<Lesson>> fetchLessons(String quarterlyId) async {
    final cacheKey = '$_lessonsListCachePrefix${_cacheSafe(quarterlyId)}';
    final cached = await _readLessonsListCache(cacheKey);
    if (cached.isNotEmpty) {
      unawaited(
        _refreshLessonsListCache(quarterlyId: quarterlyId, cacheKey: cacheKey),
      );
      return cached;
    }

    final fresh = await _fetchLessonsFromNetwork(quarterlyId);
    if (fresh.isNotEmpty) {
      await _writeLessonsListCache(cacheKey, fresh);
    }
    return fresh;
  }

  Future<List<Lesson>> _fetchLessonsFromNetwork(String quarterlyId) async {
    try {
      final parts = quarterlyId.split('/');
      final lang = parts.length >= 2 ? parts[0] : 'en';
      final qid = parts.length >= 2 ? parts[1] : quarterlyId;
      final aijResourceName = _aijResourceNameFromQid(qid);
      if (aijResourceName != null) {
        final aijLessons = await _fetchLessonsFromAijSections(
          lang: lang,
          resourceName: aijResourceName,
        );
        if (aijLessons.isNotEmpty) return aijLessons;
      }

      final parentQid = _parentQuarterlyIdForAijLeaf(qid);
      final candidateQuarterIds = <String>[
        qid,
        if (parentQid != null && parentQid != qid) parentQid,
      ];

      final urls = <String>[];
      for (final candidateQid in candidateQuarterIds) {
        urls.addAll([
          '$_baseUrl/$lang/quarterlies/$candidateQid/index.json',
          '$_baseUrl/$lang/resources/aij/$candidateQid/index.json',
          '$_baseUrl/resources/$lang/aij/$candidateQid/index.json',
          '$_baseUrl/$lang/resources/$candidateQid/index.json',
          '$_baseUrl/resources/$lang/$candidateQid/index.json',
          '$_v1BaseUrl/$lang/quarterlies/$candidateQid/index.json',
          '$_v1BaseUrl/$lang/resources/aij/$candidateQid/index.json',
          '$_v1BaseUrl/resources/$lang/aij/$candidateQid/index.json',
          '$_webBase/resources/$lang/aij/$candidateQid/index.json',
        ]);
      }

      for (final url in urls) {
        try {
          log("👶 Fetching Youth Lessons: $url");
          final response = await _dio.get(url);
          final lessons = _extractLessons(response.data);
          if (lessons.isNotEmpty) return lessons;
        } catch (_) {
          // try next candidate URL
        }
      }

      return [];
    } catch (e) {
      log("❌ Error fetching youth lessons: $e");
      rethrow;
    }
  }

  Future<void> _refreshLessonsListCache({
    required String quarterlyId,
    required String cacheKey,
  }) async {
    try {
      final fresh = await _fetchLessonsFromNetwork(quarterlyId);
      if (fresh.isNotEmpty) {
        await _writeLessonsListCache(cacheKey, fresh);
      }
    } catch (_) {
      // Keep cached lesson list when background refresh fails.
    }
  }

  Future<List<Lesson>> _readLessonsListCache(String key) async {
    if (_runtimeLessonsListCache.containsKey(key)) {
      return _runtimeLessonsListCache[key] ?? const <Lesson>[];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return const <Lesson>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Lesson>[];

      final parsed = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .map((item) => Lesson.fromJson(item))
          .toList();
      if (parsed.isNotEmpty) {
        _runtimeLessonsListCache[key] = parsed;
      }
      return parsed;
    } catch (_) {
      return const <Lesson>[];
    }
  }

  Future<void> _writeLessonsListCache(String key, List<Lesson> items) async {
    try {
      _runtimeLessonsListCache[key] = items;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        key,
        jsonEncode(items.map((lesson) => lesson.toJson()).toList()),
      );
      await prefs.setInt(
        '${key}_updated_at',
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // Cache writes are best effort only.
    }
  }

  String _cacheSafe(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  // 3. FETCH CONTENT (FIXED for provided URLs)
  Future<LessonContent> fetchLessonContent(String fullLessonId) async {
    try {
      List<String> parts = fullLessonId.split('/');
      if (parts.length < 2) throw Exception("Invalid lesson id");

      final lang = parts[0];
      final qid = parts[1];
      final lessonId = parts.length >= 3 ? parts[2] : '';
      final dayId = parts.length >= 4 ? parts[3] : '';
      final resourceName = _aijResourceNameFromQid(qid);

      // Adventech AIJ resources for 2026+ are exposed through /api/v3.
      if (resourceName != null) {
        if (lessonId.isEmpty) {
          try {
            final response = await _dio.get(
              '$_webBase/api/v3/$lang/aij/$resourceName/sections/index.json',
            );
            return _parseAijV3SectionsAsContent(response.data);
          } catch (_) {
            // Keep trying legacy routes below.
          }
        } else {
          try {
            final response = await _dio.get(
              '$_webBase/api/v3/$lang/aij/$resourceName/$lessonId/index.json',
            );
            return _parseAijV3DocumentAsContent(
              response.data,
              selectedSegmentName: dayId.isNotEmpty ? dayId : null,
            );
          } catch (_) {
            // Keep trying legacy routes below.
          }
        }
      }

      final candidateUrls = <String>[];

      if (lessonId.isNotEmpty && dayId.isNotEmpty) {
        candidateUrls.addAll([
          '$_baseUrl/$lang/quarterlies/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/$lang/resources/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/$lang/resources/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/resources/$lang/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_webBase/resources/$lang/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
        ]);
      } else if (lessonId.isNotEmpty) {
        candidateUrls.addAll([
          '$_baseUrl/$lang/quarterlies/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/$lang/resources/aij/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/$lang/resources/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/resources/$lang/$qid/lessons/$lessonId/index.json',
          '$_webBase/resources/$lang/aij/$qid/lessons/$lessonId/index.json',
        ]);
      } else {
        candidateUrls.addAll([
          '$_baseUrl/$lang/quarterlies/$qid/index.json',
          '$_baseUrl/$lang/resources/aij/$qid/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/index.json',
          '$_baseUrl/$lang/resources/$qid/index.json',
          '$_baseUrl/resources/$lang/$qid/index.json',
          '$_webBase/resources/$lang/aij/$qid/index.json',
        ]);
      }

      for (final url in candidateUrls) {
        try {
          log("📡 Requesting Content URL: $url");
          final response = await _dio.get(url);
          return _parseResponse(response.data);
        } catch (_) {
          // try next URL
        }
      }

      throw Exception("All content URL candidates failed");
    } catch (e) {
      log("⚠️ Primary fetch failed ($e), trying fallback...");
      return _fetchFallbackContent(fullLessonId);
    }
  }

  Future<List<Lesson>> _fetchLessonsFromAijSections({
    required String lang,
    required String resourceName,
  }) async {
    try {
      final response = await _dio.get(
        '$_webBase/api/v3/$lang/aij/$resourceName/sections/index.json',
      );
      dynamic data = response.data;
      if (data is String) data = json.decode(data);
      if (data is! Map) return const <Lesson>[];

      final sections = data['sections'];
      if (sections is! List) return const <Lesson>[];

      final lessons = <Lesson>[];
      for (final section in sections) {
        if (section is! Map) continue;
        final documents = section['documents'];
        if (documents is! List) continue;

        for (final docNode in documents) {
          if (docNode is! Map) continue;
          final doc = Map<String, dynamic>.from(docNode);
          final docName = (doc['name'] ?? '').toString().trim();
          final title = (doc['title'] ?? '').toString().trim();
          if (docName.isEmpty || title.isEmpty) continue;

          lessons.add(
            Lesson.fromJson({
              'id': docName,
              'index': docName,
              'title': title,
              'start_date': (doc['startDate'] ?? doc['date'] ?? '').toString(),
              'end_date': (doc['endDate'] ?? '').toString(),
              'subtitle': (doc['subtitle'] ?? '').toString(),
              'cover': (doc['cover'] ?? '').toString(),
              'path': (doc['index'] ?? 'en/aij/$resourceName/$docName')
                  .toString(),
            }),
          );
        }
      }

      return lessons;
    } catch (_) {
      return const <Lesson>[];
    }
  }

  LessonContent _parseAijV3SectionsAsContent(dynamic raw) {
    dynamic data = raw;
    if (data is String) data = json.decode(data);
    if (data is! Map) {
      return LessonContent(days: [], title: "Content Unavailable");
    }

    final sections = data['sections'];
    if (sections is! List) {
      return LessonContent(days: [], title: "Content Unavailable");
    }

    final days = <Day>[];
    for (final section in sections) {
      if (section is! Map) continue;
      final documents = section['documents'];
      if (documents is! List) continue;

      for (final docNode in documents) {
        if (docNode is! Map) continue;
        final doc = Map<String, dynamic>.from(docNode);
        final docName = (doc['name'] ?? '').toString().trim();
        final title = (doc['title'] ?? '').toString().trim();
        if (docName.isEmpty || title.isEmpty) continue;

        days.add(
          Day(
            id: docName,
            index: docName,
            title: title,
            date: (doc['startDate'] ?? doc['date'] ?? '').toString(),
            content: '',
            bible: const <BibleVerse>[],
          ),
        );
      }
    }

    String cover = '';
    final covers = data['covers'];
    if (covers is Map) {
      cover =
          (covers['portrait'] ?? covers['square'] ?? covers['landscape'] ?? '')
              .toString();
    }

    return LessonContent(
      id: (data['id'] ?? '').toString(),
      index: (data['index'] ?? '').toString(),
      title: (data['title'] ?? '').toString(),
      subtitle: (data['subtitle'] ?? '').toString(),
      content: (data['description'] ?? data['introduction'] ?? '').toString(),
      cover: cover,
      days: days,
    );
  }

  LessonContent _parseAijV3DocumentAsContent(
    dynamic raw, {
    String? selectedSegmentName,
  }) {
    dynamic data = raw;
    if (data is String) data = json.decode(data);
    if (data is! Map) {
      return LessonContent(days: [], title: "Content Unavailable");
    }

    final segmentsRaw = data['segments'];
    final segments = segmentsRaw is List ? segmentsRaw : const <dynamic>[];
    if (segments.isEmpty) {
      return LessonContent(
        id: (data['id'] ?? '').toString(),
        index: (data['index'] ?? '').toString(),
        title: (data['title'] ?? 'Content Unavailable').toString(),
        subtitle: (data['subtitle'] ?? '').toString(),
        date: (data['startDate'] ?? '').toString(),
        content: '',
        days: const <Day>[],
      );
    }

    int selectedIndex = 0;
    if (selectedSegmentName != null && selectedSegmentName.trim().isNotEmpty) {
      final match = segments.indexWhere(
        (seg) =>
            seg is Map &&
            (seg['name'] ?? '').toString().toLowerCase() ==
                selectedSegmentName.toLowerCase(),
      );
      if (match >= 0) selectedIndex = match;
    }
    selectedIndex = selectedIndex.clamp(0, math.max(0, segments.length - 1));

    final selected = Map<String, dynamic>.from(segments[selectedIndex] as Map);
    final selectedTitle = (selected['title'] ?? data['title'] ?? '').toString();
    final selectedDate = (selected['date'] ?? data['startDate'] ?? '')
        .toString();
    final selectedBlocks = (selected['blocks'] is List)
        ? (selected['blocks'] as List)
        : const <dynamic>[];
    final selectedContent = _blocksToHtml(selectedBlocks);

    final days = <Day>[];
    for (int i = 0; i < segments.length; i++) {
      final seg = segments[i];
      if (seg is! Map) continue;
      final mapped = Map<String, dynamic>.from(seg);
      final segName = (mapped['name'] ?? '${i + 1}').toString();
      final segTitle = (mapped['title'] ?? 'Section ${i + 1}').toString();
      final segDate = (mapped['date'] ?? '').toString();
      final segBlocks = (mapped['blocks'] is List)
          ? (mapped['blocks'] as List)
          : const <dynamic>[];

      days.add(
        Day(
          id: segName,
          index: segName,
          title: segTitle,
          date: segDate,
          content: _blocksToHtml(segBlocks),
          bible: const <BibleVerse>[],
        ),
      );
    }

    return LessonContent(
      id: (data['id'] ?? '').toString(),
      index: (data['index'] ?? '').toString(),
      title: selectedTitle.isNotEmpty
          ? selectedTitle
          : (data['title'] ?? '').toString(),
      subtitle: (data['subtitle'] ?? '').toString(),
      date: selectedDate,
      content: selectedContent,
      cover: (selected['cover'] ?? data['cover'] ?? '').toString(),
      days: days.length > 1 ? days : const <Day>[],
    );
  }

  String _blocksToHtml(List<dynamic> blocks) {
    if (blocks.isEmpty) return '';
    final buffer = StringBuffer();

    for (final node in blocks) {
      if (node is! Map) continue;
      final block = Map<String, dynamic>.from(node);
      final type = (block['type'] ?? '').toString().toLowerCase();

      if (type == 'image') {
        final src = (block['src'] ?? '').toString().trim();
        final caption = (block['caption'] ?? '').toString().trim();
        if (src.isNotEmpty) {
          buffer.writeln('<p><img src="$src" /></p>');
        }
        if (caption.isNotEmpty) {
          buffer.writeln('<p><em>${_renderInlineMarkdown(caption)}</em></p>');
        }
        continue;
      }

      if (type == 'list') {
        final items = block['items'];
        if (items is List && items.isNotEmpty) {
          buffer.writeln('<ul>');
          for (final rawItem in items) {
            if (rawItem is! Map) continue;
            final itemMarkdown = (rawItem['markdown'] ?? '').toString();
            if (itemMarkdown.trim().isEmpty) continue;
            buffer.writeln('<li>${_renderInlineMarkdown(itemMarkdown)}</li>');
          }
          buffer.writeln('</ul>');
        }
        continue;
      }

      final markdown = (block['markdown'] ?? '').toString();
      if (markdown.trim().isEmpty) continue;
      buffer.writeln('<p>${_renderInlineMarkdown(markdown)}</p>');
    }

    return buffer.toString().trim();
  }

  String _renderInlineMarkdown(String raw) {
    var text = raw.trim();
    if (text.isEmpty) return '';

    text = text.replaceAll('\\\n', '<br/>');
    text = text.replaceAll('\n', '<br/>');
    text = text.replaceAllMapped(
      RegExp(r'\^\[([^\]]+)\]\(\{[^)]*\}\)'),
      (m) => m.group(1) ?? '',
    );
    text = text.replaceAllMapped(
      RegExp(r'\[([^\]]+)\]\(sspm[^)]+\)'),
      (m) => m.group(1) ?? '',
    );
    text = text.replaceAllMapped(
      RegExp(r'\*\*([^*]+)\*\*'),
      (m) => '<strong>${m.group(1) ?? ''}</strong>',
    );
    text = text.replaceAllMapped(
      RegExp(r'_([^_]+)_'),
      (m) => '<em>${m.group(1) ?? ''}</em>',
    );
    return text;
  }

  // Helper to parse JSON safely
  LessonContent _parseResponse(dynamic data) {
    if (data is String) data = json.decode(data);

    final content = LessonContent.fromJson(data);

    // Strict validation
    bool isEmpty =
        (content.content?.isEmpty ?? true) &&
        (content.days?.isEmpty ?? true) &&
        (content.pdf?.isEmpty ?? true);

    if (isEmpty) {
      throw Exception("Empty content structure");
    }
    return content;
  }

  // 4. FALLBACK (Resource API)
  Future<LessonContent> _fetchFallbackContent(String id) async {
    try {
      final parts = id.split('/');
      if (parts.length < 2) throw Exception("Invalid ID");

      final lang = parts[0];
      final qid = parts[1];
      final lessonId = parts.length >= 3 ? parts[2] : '';
      final dayId = parts.length >= 4 ? parts[3] : '';

      final fallbackUrls = <String>[];
      if (lessonId.isNotEmpty && dayId.isNotEmpty) {
        fallbackUrls.addAll([
          '$_baseUrl/$lang/resources/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/$lang/resources/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_baseUrl/resources/$lang/$qid/lessons/$lessonId/days/$dayId/read/index.json',
          '$_webBase/resources/$lang/aij/$qid/lessons/$lessonId/days/$dayId/read/index.json',
        ]);
      } else if (lessonId.isNotEmpty) {
        fallbackUrls.addAll([
          '$_baseUrl/$lang/resources/aij/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/$lang/resources/$qid/lessons/$lessonId/index.json',
          '$_baseUrl/resources/$lang/$qid/lessons/$lessonId/index.json',
          '$_webBase/resources/$lang/aij/$qid/lessons/$lessonId/index.json',
        ]);
      } else {
        fallbackUrls.addAll([
          '$_baseUrl/$lang/resources/aij/$qid/index.json',
          '$_baseUrl/resources/$lang/aij/$qid/index.json',
          '$_baseUrl/$lang/resources/$qid/index.json',
          '$_baseUrl/resources/$lang/$qid/index.json',
          '$_webBase/resources/$lang/aij/$qid/index.json',
        ]);
      }

      for (final url in fallbackUrls) {
        try {
          log("🔄 Trying Resource API: $url");
          final response = await _dio.get(url);
          return _parseResponse(response.data);
        } catch (_) {
          // try next fallback
        }
      }

      throw Exception("No fallback URL returned content");
    } catch (e) {
      return LessonContent(days: [], title: "Content Unavailable");
    }
  }

  List<Lesson> _extractLessons(dynamic rawData) {
    dynamic data = rawData;
    if (data is String) data = json.decode(data);
    if (data is! Map) return [];

    final quarterly = (data['quarterly'] is Map)
        ? Map<String, dynamic>.from(data['quarterly'])
        : null;

    final sources = <dynamic>[
      data['lessons'],
      data['toc'],
      data['children'],
      data['items'],
      data['sections'],
      data['quarterlies'],
      data['resources'],
      data['results'],
      data['rows'],
      quarterly?['lessons'],
      quarterly?['toc'],
      quarterly?['children'],
      quarterly?['items'],
      quarterly?['sections'],
      quarterly?['resources'],
      quarterly?['results'],
      quarterly?['rows'],
    ];

    final dedupe = <String>{};

    Lesson? toLesson(Map<String, dynamic> jsonMap) {
      final rawPathOrUrl =
          (jsonMap['path'] ??
                  jsonMap['url'] ??
                  jsonMap['href'] ??
                  jsonMap['link'] ??
                  jsonMap['target'] ??
                  '')
              .toString();
      final extractedId = _extractIdFromPath(rawPathOrUrl);
      final rawId = (jsonMap['id'] ?? jsonMap['index'] ?? extractedId)
          .toString()
          .trim();
      final rawTitle = (jsonMap['title'] ?? jsonMap['name'] ?? jsonMap['label'])
          .toString()
          .trim();

      if (rawId.isEmpty && rawTitle.isEmpty) return null;
      if (rawTitle.isEmpty) return null;

      final dedupeKey = '$rawId|$rawTitle';
      if (dedupe.contains(dedupeKey)) return null;
      dedupe.add(dedupeKey);

      return Lesson.fromJson({
        'id': rawId,
        'title': rawTitle,
        'start_date':
            (jsonMap['start_date'] ??
                    jsonMap['date'] ??
                    jsonMap['human_date'] ??
                    '')
                .toString(),
        'end_date': (jsonMap['end_date'] ?? '').toString(),
        'subtitle': (jsonMap['subtitle'] ?? jsonMap['description']),
        'cover': (jsonMap['cover'] ?? jsonMap['image'] ?? '').toString(),
        'index': (jsonMap['index'] ?? '').toString(),
        'path': rawPathOrUrl,
      });
    }

    for (final source in sources) {
      if (source is List && source.isNotEmpty) {
        final lessons = source
            .map((item) {
              final candidate = _coerceLessonCandidate(item);
              if (candidate == null) return null;
              return toLesson(candidate);
            })
            .whereType<Lesson>()
            .toList();

        if (lessons.isNotEmpty) return lessons;
      }
    }

    for (final node in _collectMapNodes(data)) {
      final lesson = toLesson(node);
      if (lesson != null) {
        return [lesson];
      }
    }

    return [];
  }

  Map<String, dynamic>? _coerceLessonCandidate(dynamic item) {
    if (item is Map) return Map<String, dynamic>.from(item);
    if (item is! String) return null;

    final raw = item.trim();
    if (raw.isEmpty) return null;
    final lower = raw.toLowerCase();
    if (lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.pdf')) {
      return null;
    }

    final extractedId = _extractIdFromPath(raw);
    final fallbackId = raw.split('/').last;
    final id = (extractedId.isNotEmpty ? extractedId : fallbackId).trim();
    if (id.isEmpty) return null;

    final isNumber = RegExp(r'^\d{1,3}$').hasMatch(id);
    final title = isNumber ? 'Lesson $id' : id.replaceAll('-', ' ');
    return {'id': id, 'title': title, 'index': id, 'path': raw};
  }

  List<Map<String, dynamic>> _collectMapNodes(dynamic root) {
    final out = <Map<String, dynamic>>[];

    void walk(dynamic value) {
      if (value is Map) {
        final mapped = Map<String, dynamic>.from(value);
        out.add(mapped);
        for (final child in mapped.values) {
          walk(child);
        }
      } else if (value is List) {
        for (final child in value) {
          walk(child);
        }
      }
    }

    walk(root);
    return out;
  }

  String _extractIdFromPath(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '';

    final normalized = value.split('?').first.toLowerCase();

    final lessonPath = RegExp(
      r'/lessons/([a-z0-9-]+)/?',
    ).firstMatch(normalized);
    if (lessonPath != null) return lessonPath.group(1) ?? '';

    final quarterlyPath = RegExp(
      r'(\d{4}-\d{2}-[a-z0-9-]+)(?:/index\.json)?/?$',
    ).firstMatch(normalized);
    if (quarterlyPath != null) return quarterlyPath.group(1) ?? '';

    return '';
  }

  String? _parentQuarterlyIdForAijLeaf(String qidRaw) {
    final qid = qidRaw.toLowerCase();
    final primaryMatch = RegExp(
      r'^(\d{4}-\d{2})-(zaijprsg|yaijprtgtg)$',
    ).firstMatch(qid);
    if (primaryMatch != null) {
      return '${primaryMatch.group(1)}-pr';
    }

    final kindergartenMatch = RegExp(
      r'^(\d{4}-\d{2})-(zaijkdsg|yaijkdtgtg)$',
    ).firstMatch(qid);
    if (kindergartenMatch != null) {
      return '${kindergartenMatch.group(1)}-kd';
    }

    return null;
  }

  String? _aijResourceNameFromQid(String qidRaw) {
    final qid = qidRaw.trim().toLowerCase();
    final direct = RegExp(
      r'^\d{4}-\d{2}-(pr|pr-tg|kd|kd-tg|bg|bg-tg)$',
    ).firstMatch(qid);
    if (direct != null) return qid;

    final primaryLegacy = RegExp(
      r'^(\d{4}-\d{2})-(zaijprsg|yaijprtgtg)$',
    ).firstMatch(qid);
    if (primaryLegacy != null) {
      final quarter = primaryLegacy.group(1)!;
      final type = primaryLegacy.group(2)!;
      return type == 'yaijprtgtg' ? '$quarter-pr-tg' : '$quarter-pr';
    }

    final kindergartenLegacy = RegExp(
      r'^(\d{4}-\d{2})-(zaijkdsg|yaijkdtgtg)$',
    ).firstMatch(qid);
    if (kindergartenLegacy != null) {
      final quarter = kindergartenLegacy.group(1)!;
      final type = kindergartenLegacy.group(2)!;
      return type == 'yaijkdtgtg' ? '$quarter-kd-tg' : '$quarter-kd';
    }

    return null;
  }
}
