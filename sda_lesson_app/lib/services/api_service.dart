import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sda_lesson_app/models/quarterly.dart';
import 'package:sda_lesson_app/models/lesson.dart';
import 'package:sda_lesson_app/models/lesson_content.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:developer';
import 'package:shared_preferences/shared_preferences.dart';

final apiProvider = Provider((ref) => ApiService());

class ApiService {
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );
  static final Map<String, List<Quarterly>> _runtimeQuarterlyCache =
      <String, List<Quarterly>>{};
  static final Map<String, List<Lesson>> _runtimeLessonsListCache =
      <String, List<Lesson>>{};
  static final Map<String, LessonContent> _runtimeLessonContentCache =
      <String, LessonContent>{};
  static final Map<String, Map<String, dynamic>> _runtimeQuarterlyDetailsCache =
      <String, Map<String, dynamic>>{};
  static const String _quarterliesIndexCachePrefix = 'quarterlies_index_cache_';
  static const String _groupQuarterlyCachePrefix = 'quarterly_group_cache_';
  static const String _aijResourcesCachePrefix = 'aij_resources_cache_';
  static const String _lessonsListCachePrefix = 'lessons_list_cache_';
  static const String _quarterlyDetailsCachePrefix = 'quarterly_details_cache_';
  static const String _lessonContentCachePrefix = 'lesson_content_cache_';
  static const Duration _quarterlyCacheRefreshAge = Duration(hours: 12);
  static const Map<String, String> _explicitAijTitles = {
    '2026-01-pr': 'Student YAQ1: My God Is Loving',
    '2026-01-pr-tg': 'Teacher YAQ1: My God Is Loving',
    '2026-01-kd': 'Student YAQ1: My God Is Loving',
    '2026-01-kd-tg': 'Teacher YAQ1: My God Is Loving',
    '2026-01-zaijprsg': 'Student YAQ1: My God Is Loving',
    '2026-01-yaijprtgtg': 'Teacher YAQ1: My God Is Loving',
    '2026-01-zaijkdsg': 'Student YAQ1: My God Is Loving',
    '2026-01-yaijkdtgtg': 'Teacher YAQ1: My God Is Loving',
  };

  // 1. URLS - V2 API (Supports Alive in Jesus)
  static const String _localProxy = 'http://127.0.0.1:8787';
  static const String _publicApi = 'https://sabbath-school.adventech.io/api/v2';

  // 2. DYNAMIC BASE URL
  String get baseUrl {
    if (kIsWeb) return _localProxy;
    if (Platform.isAndroid || Platform.isIOS) return _publicApi;
    return _localProxy;
  }

  // 3. GET QUARTERLIES
  Future<List<Quarterly>> getQuarterlies(String lang) async {
    final cacheKey = '$_quarterliesIndexCachePrefix${_cacheSafe(lang)}';
    final cached = await _readQuarterlyListCache(cacheKey);
    if (cached.isNotEmpty) {
      if (!await _isQuarterlyListCacheFresh(cacheKey)) {
        unawaited(_refreshQuarterliesIndex(lang));
      }
      return cached;
    }

    try {
      final fresh = await _fetchQuarterliesFromNetwork(lang);
      if (fresh.isNotEmpty) {
        await _writeQuarterlyListCache(cacheKey, fresh);
      }
      return fresh;
    } catch (e) {
      log("❌ Error fetching quarterlies: $e");
      throw Exception('Failed to fetch quarterlies: $e');
    }
  }

  Future<List<Quarterly>> _fetchQuarterliesFromNetwork(String lang) async {
    final String url = (baseUrl == _publicApi)
        ? '$baseUrl/$lang/quarterlies/index.json'
        : '$baseUrl/quarterlies/$lang';

    log("📡 Fetching Quarterlies from: $url");

    final response = await _dio.get(url);
    var rawData = response.data;

    if (rawData is String) {
      rawData = json.decode(rawData);
    }

    List<dynamic> listData = [];

    if (rawData is Map && rawData.containsKey('quarterlies')) {
      listData = rawData['quarterlies'];
    } else if (rawData is List) {
      listData = rawData;
    }

    return listData.map((e) => Quarterly.fromJson(e)).toList();
  }

  Future<void> _refreshQuarterliesIndex(String lang) async {
    try {
      final fresh = await _fetchQuarterliesFromNetwork(lang);
      if (fresh.isEmpty) return;
      final cacheKey = '$_quarterliesIndexCachePrefix${_cacheSafe(lang)}';
      await _writeQuarterlyListCache(cacheKey, fresh);
    } catch (_) {
      // Keep existing cached data if refresh fails.
    }
  }

  // 3b. GET QUARTERLIES BY GROUP (Alive in Jesus sub-categories)
  Future<List<Quarterly>> getQuarterliesByGroup(
    String lang,
    String group,
  ) async {
    final cacheKey =
        '$_groupQuarterlyCachePrefix${_cacheSafe(lang)}_${_cacheSafe(group)}';
    final cached = await _readQuarterlyListCache(cacheKey);
    if (cached.isNotEmpty) {
      unawaited(_refreshQuarterliesByGroup(lang: lang, group: group));
      return cached;
    }

    try {
      final fresh = await _fetchQuarterliesByGroupFromNetwork(
        lang: lang,
        group: group,
      );
      if (fresh.isNotEmpty) {
        await _writeQuarterlyListCache(cacheKey, fresh);
      }
      return fresh;
    } catch (e) {
      log("❌ Error fetching grouped quarterlies ($group): $e");
      return [];
    }
  }

  // 3c. GET ALIVE IN JESUS RESOURCES (Primary/Kindergarten/Babies are often here first)
  Future<List<Quarterly>> getAliveInJesusResources(String lang) async {
    final cacheKey = '$_aijResourcesCachePrefix${_cacheSafe(lang)}';
    final cached = await _readQuarterlyListCache(cacheKey);
    if (cached.isNotEmpty) {
      final cleaned = _dropFutureSyntheticAijFallbacks(cached);
      final enriched = _withAliveInJesusFallbacks(lang, cleaned);
      final cachedIds = cached.map((item) => item.id).join('|');
      final enrichedIds = enriched.map((item) => item.id).join('|');
      if (enrichedIds != cachedIds) {
        await _writeQuarterlyListCache(cacheKey, enriched);
      }
      if (!await _isQuarterlyListCacheFresh(cacheKey)) {
        unawaited(_refreshAliveInJesusResources(lang: lang));
      }
      return enriched;
    }

    return _fetchAliveInJesusResourcesFromNetwork(lang: lang);
  }

  Future<List<Quarterly>> _fetchAliveInJesusResourcesFromNetwork({
    required String lang,
  }) async {
    final merged = <String, Quarterly>{};

    // Adventech resources app source for latest AIJ (Primary/Kindergarten/Beginners).
    try {
      final v3Response = await _dio.get(
        'https://sabbath-school.adventech.io/api/v3/$lang/aij/index.json',
      );
      final parsedV3 = _parseAijV3IndexFeed(v3Response.data, lang);
      for (final item in parsedV3) {
        _upsertQuarterly(merged, item);
      }
    } catch (_) {
      // Continue with v1/v2 fallback feeds.
    }

    final endpoints = <String>[
      'https://sabbath-school.adventech.io/api/v2/$lang/resources/aij/index.json',
      'https://sabbath-school.adventech.io/api/v2/resources/$lang/aij/index.json',
      'https://sabbath-school.adventech.io/api/v2/$lang/resources/index.json',
      'https://sabbath-school.adventech.io/api/v2/resources/$lang/index.json',
      'https://sabbath-school.adventech.io/api/v1/$lang/resources/aij/index.json',
      'https://sabbath-school.adventech.io/api/v1/resources/$lang/aij/index.json',
    ];

    for (final url in endpoints) {
      try {
        final response = await _dio.get(url);
        final parsed = _parseResourcesPayload(response.data, lang);
        for (final item in parsed) {
          _upsertQuarterly(merged, item);
        }
      } catch (_) {
        // Keep trying other endpoints. Resource paths vary across feeds.
      }
    }

    // Probe quarterly-level resource containers that may not be present in index feeds.
    final containerSuffixes = <String>[
      'pr',
      'pr-tg',
      'kd',
      'kd-tg',
      'bg',
      'bg-tg',
      'bb',
    ];
    final quarterCodes = _recentQuarterCodes();
    for (final quarter in quarterCodes) {
      for (final suffix in containerSuffixes) {
        final candidate = '$quarter-$suffix';
        final probed = await _probeQuarterlyOrResource(lang, candidate);
        for (final q in probed) {
          _upsertQuarterly(merged, q);
        }
      }
    }

    final results = _withAliveInJesusFallbacks(lang, merged.values);
    if (results.isNotEmpty) {
      final cacheKey = '$_aijResourcesCachePrefix${_cacheSafe(lang)}';
      await _writeQuarterlyListCache(cacheKey, results);
    }
    return results;
  }

  Future<List<Quarterly>> _fetchQuarterliesByGroupFromNetwork({
    required String lang,
    required String group,
  }) async {
    final String v2Url = (baseUrl == _publicApi)
        ? '$baseUrl/$lang/quarterlies/index.json'
        : '$baseUrl/quarterlies/$lang';

    log("📡 Fetching Quarterlies by group: $group");

    final response = await _dio.get(v2Url, queryParameters: {'group': group});
    final v2Results = _parseQuarterliesPayload(response.data);

    // Some feeds return only a subset on v2. Fall back to v1 grouped endpoint.
    if (v2Results.length > 1) return v2Results;

    final v1Url =
        'https://sabbath-school.adventech.io/api/v1/$lang/quarterlies/index.json';
    final v1Response = await _dio.get(v1Url, queryParameters: {'group': group});
    final v1Results = _parseQuarterliesPayload(v1Response.data);

    // Merge + dedupe by id.
    final merged = <String, Quarterly>{
      for (final q in [...v2Results, ...v1Results]) q.id: q,
    };
    return merged.values.toList();
  }

  Future<void> _refreshQuarterliesByGroup({
    required String lang,
    required String group,
  }) async {
    try {
      final fresh = await _fetchQuarterliesByGroupFromNetwork(
        lang: lang,
        group: group,
      );
      if (fresh.isEmpty) return;
      final cacheKey =
          '$_groupQuarterlyCachePrefix${_cacheSafe(lang)}_${_cacheSafe(group)}';
      await _writeQuarterlyListCache(cacheKey, fresh);
    } catch (_) {
      // Keep existing cached data if refresh fails.
    }
  }

  Future<void> _refreshAliveInJesusResources({required String lang}) async {
    try {
      await _fetchAliveInJesusResourcesFromNetwork(lang: lang);
    } catch (_) {
      // Keep existing cached data if refresh fails.
    }
  }

  String _cacheSafe(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  Future<List<Quarterly>> _readQuarterlyListCache(String key) async {
    if (_runtimeQuarterlyCache.containsKey(key)) {
      return _runtimeQuarterlyCache[key] ?? const <Quarterly>[];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return const <Quarterly>[];

      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <Quarterly>[];

      final parsed = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .map((item) => Quarterly.fromJson(_normalizeQuarterlyJson(item)))
          .toList();

      if (parsed.isNotEmpty) {
        _runtimeQuarterlyCache[key] = parsed;
      }
      return parsed;
    } catch (_) {
      return const <Quarterly>[];
    }
  }

  Future<void> _writeQuarterlyListCache(
    String key,
    List<Quarterly> items,
  ) async {
    try {
      _runtimeQuarterlyCache[key] = items;
      final prefs = await SharedPreferences.getInstance();
      final serialized = jsonEncode(
        items
            .map(
              (q) => <String, dynamic>{
                'id': q.id,
                'title': q.title,
                'description': q.description,
                'group': q.group,
                'human_date': q.humanDate,
                'cover': q.coverUrl,
              },
            )
            .toList(),
      );
      await prefs.setString(key, serialized);
      await prefs.setInt(
        '${key}_updated_at',
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // Ignore cache write failures.
    }
  }

  Future<bool> _isQuarterlyListCacheFresh(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final updatedAt = prefs.getInt('${key}_updated_at');
      if (updatedAt == null) return false;
      final age = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(updatedAt),
      );
      return age < _quarterlyCacheRefreshAge;
    } catch (_) {
      return false;
    }
  }

  List<Quarterly> _withAliveInJesusFallbacks(
    String lang,
    Iterable<Quarterly> items,
  ) {
    final merged = <String, Quarterly>{};
    for (final item in items) {
      _upsertQuarterly(merged, item);
    }

    for (final fallback in _buildSyntheticAijFallbacks(lang)) {
      _upsertQuarterly(merged, fallback);
    }

    final results = merged.values.toList();
    results.sort(_compareAijQuarterlies);
    return results;
  }

  List<Quarterly> _dropFutureSyntheticAijFallbacks(List<Quarterly> items) {
    final currentQuarter = _quarterSortKey(_recentQuarterCodes().first);
    return items.where((item) {
      final itemQuarter = _quarterSortKey(item.id);
      if (itemQuarter <= currentQuarter) return true;

      final cleanId = item.id.toLowerCase().split('/').last;
      final isDirectAijFallback = RegExp(
        r'^\d{4}-\d{2}-(pr|pr-tg|kd|kd-tg|bg|bg-tg)$',
      ).hasMatch(cleanId);
      if (!isDirectAijFallback) return true;

      final syntheticTitle = _syntheticAijTitle(cleanId).toLowerCase();
      return item.title.toLowerCase().trim() != syntheticTitle;
    }).toList();
  }

  List<Quarterly> _buildSyntheticAijFallbacks(String lang) {
    const suffixes = <String>['pr', 'pr-tg', 'kd', 'kd-tg', 'bg', 'bg-tg'];

    return [
      for (final quarter in _recentQuarterCodes())
        for (final suffix in suffixes)
          _buildSyntheticAijQuarterly(lang: lang, id: '$quarter-$suffix'),
    ];
  }

  int _compareAijQuarterlies(Quarterly a, Quarterly b) {
    final bQuarter = _quarterSortKey(b.id);
    final aQuarter = _quarterSortKey(a.id);
    if (bQuarter != aQuarter) return bQuarter.compareTo(aQuarter);

    final aType = _aijTypePriority(a.id);
    final bType = _aijTypePriority(b.id);
    if (aType != bType) return aType.compareTo(bType);

    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  int _quarterSortKey(String idRaw) {
    final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(idRaw.toLowerCase());
    if (match == null) return 0;
    final year = int.tryParse(match.group(1) ?? '') ?? 0;
    final quarter = int.tryParse(match.group(2) ?? '') ?? 0;
    return (year * 10) + quarter;
  }

  int _aijTypePriority(String idRaw) {
    final id = idRaw.toLowerCase().split('/').last;
    if (id.endsWith('-pr')) return 0;
    if (id.endsWith('-pr-tg')) return 1;
    if (id.endsWith('-kd')) return 2;
    if (id.endsWith('-kd-tg')) return 3;
    if (id.endsWith('-bg')) return 4;
    if (id.endsWith('-bg-tg')) return 5;
    if (id.contains('bb')) return 6;
    return 20;
  }

  // 3d. DISCOVER RECENT AIJ QUARTERLIES DIRECTLY BY ID PATTERN
  // Helps when index/group feeds lag behind freshly-published Q1 entries.
  Future<List<Quarterly>> discoverRecentAliveInJesusQuarterlies(
    String lang,
  ) async {
    final quarterCodes = _recentQuarterCodes();
    const suffixes = <String>[
      'pr',
      'pr-tg',
      'kd',
      'kd-tg',
      'bg',
      'zaijbgsg',
      'yaijbgtgtg',
      'bg-tg',
      'zaijbbpb',
      'yaijbbtg',
      'xaijbbpthone',
      'xaijbbpth2one',
      'xaijbbpth3one',
      'xaijbbpth4one',
    ];

    final discovered = <String, Quarterly>{};

    for (final quarter in quarterCodes) {
      for (final suffix in suffixes) {
        final id = '$quarter-$suffix';
        final items = await _probeQuarterlyOrResource(lang, id);
        for (final item in items) {
          discovered[item.id] = item;
        }
      }
    }

    return discovered.values.toList();
  }

  Future<List<Quarterly>> discoverBabiesSiblingQuarterlies(
    String seedQuarterlyId,
  ) async {
    try {
      final seed = seedQuarterlyId.contains('/')
          ? seedQuarterlyId.split('/').last
          : seedQuarterlyId;
      final lower = seed.toLowerCase();

      final hasBabiesPattern = lower.contains('aijbb');
      if (!hasBabiesPattern) return [];

      final match = RegExp(r'^(\d{4}-\d{2})-').firstMatch(seed);
      if (match == null) return [];
      final quarter = match.group(1)!;

      final candidates = <String>[
        '$quarter-zaijbbpb',
        '$quarter-yaijbbtg',
        '$quarter-xaijbbpthone',
        '$quarter-xaijbbpth2one',
        '$quarter-xaijbbpth3one',
        '$quarter-xaijbbpth4one',
      ];

      final discovered = <String, Quarterly>{};

      for (final candidate in candidates) {
        final items = await _probeQuarterlyOrResource('en', candidate);
        for (final item in items) {
          discovered[item.id] = item;
        }
      }

      return discovered.values.toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<Quarterly>> _probeQuarterlyOrResource(
    String lang,
    String id,
  ) async {
    final urls = <String>[
      'https://sabbath-school.adventech.io/api/v2/$lang/quarterlies/$id/index.json',
      'https://sabbath-school.adventech.io/api/v2/$lang/resources/aij/$id/index.json',
      'https://sabbath-school.adventech.io/api/v2/resources/$lang/aij/$id/index.json',
      'https://sabbath-school.adventech.io/api/v2/$lang/resources/$id/index.json',
      'https://sabbath-school.adventech.io/api/v2/resources/$lang/$id/index.json',
      'https://sabbath-school.adventech.io/api/v1/$lang/quarterlies/$id/index.json',
      'https://sabbath-school.adventech.io/api/v1/$lang/resources/aij/$id/index.json',
      'https://sabbath-school.adventech.io/api/v1/resources/$lang/aij/$id/index.json',
      'https://sabbath-school.adventech.io/resources/$lang/aij/$id/index.json',
    ];

    final discovered = <String, Quarterly>{};

    for (final url in urls) {
      try {
        final response = await _dio.get(url);
        dynamic payload = response.data;
        if (payload is String) {
          if (_looksLikeHtml(payload)) continue;
          payload = json.decode(payload);
        }

        if (payload is Map) {
          final directQuarterly = (payload['quarterly'] is Map)
              ? Map<String, dynamic>.from(payload['quarterly'])
              : (payload.containsKey('title') ||
                    payload.containsKey('id') ||
                    payload.containsKey('index'))
              ? Map<String, dynamic>.from(payload)
              : null;

          if (directQuarterly != null && directQuarterly.isNotEmpty) {
            final normalized = _normalizeQuarterlyJson(directQuarterly);
            normalized['id'] = normalized['id'].toString().isEmpty
                ? '$lang/$id'
                : normalized['id'];
            discovered[normalized['id']] = Quarterly.fromJson(normalized);
          }
        }

        final parsedFromResources = _parseResourcesPayload(payload, lang);
        for (final item in parsedFromResources) {
          discovered[item.id] = item;
        }
      } catch (_) {
        // Keep probing other URL forms.
      }
    }

    return discovered.values.toList();
  }

  List<Quarterly> _parseQuarterliesPayload(dynamic rawData) {
    dynamic payload = rawData;
    if (payload is String) {
      payload = json.decode(payload);
    }

    List<dynamic> listData = [];
    if (payload is Map && payload.containsKey('quarterlies')) {
      listData = payload['quarterlies'];
    } else if (payload is List) {
      listData = payload;
    }

    return listData
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .map(_normalizeQuarterlyJson)
        .map((e) => Quarterly.fromJson(e))
        .toList();
  }

  Map<String, dynamic> _normalizeQuarterlyJson(Map<String, dynamic> data) {
    final normalized = Map<String, dynamic>.from(data);

    // v1 sometimes uses "index" for id.
    normalized['id'] ??= normalized['index'] ?? '';
    normalized['title'] ??= '';
    normalized['description'] ??= '';
    normalized['human_date'] ??= normalized['date'] ?? '';
    normalized['cover'] ??= '';
    final rawGroup =
        (normalized['group'] ??
                (normalized['quarterly_group'] is Map
                    ? normalized['quarterly_group']['name']
                    : normalized['quarterly_group']) ??
                '')
            .toString();
    normalized['group'] = _normalizeGroupValue(rawGroup);

    return normalized;
  }

  List<Quarterly> _parseResourcesPayload(dynamic rawData, String lang) {
    dynamic payload = rawData;
    if (payload is String) {
      if (_looksLikeHtml(payload)) return [];
      payload = json.decode(payload);
    }

    final mapNodes = _collectMapNodes(payload);
    final discovered = <String, Quarterly>{};

    for (final node in mapNodes) {
      final rawPathOrUrl =
          (node['path'] ?? node['url'] ?? node['href'] ?? node['link'] ?? '')
              .toString();
      final rawId =
          (node['id'] ??
                  node['index'] ??
                  node['slug'] ??
                  _extractQuarterlyIdFromPath(rawPathOrUrl, lang))
              .toString();
      final rawTitle =
          (node['title'] ??
                  node['name'] ??
                  node['label'] ??
                  node['description'] ??
                  '')
              .toString();
      final rawGroup = (node['group'] ?? '').toString().toLowerCase();
      final rawPath =
          (node['path'] ?? node['url'] ?? node['href'] ?? node['link'] ?? '')
              .toString()
              .toLowerCase();

      if (rawId.isEmpty) continue;

      final idLower = rawId.toLowerCase();
      final titleLower = rawTitle.toLowerCase();
      final looksAij =
          idLower.contains('zaij') ||
          idLower.contains('aij') ||
          idLower.contains('alive-in-jesus') ||
          idLower.endsWith('-pr') ||
          idLower.endsWith('-kd') ||
          idLower.endsWith('-bg') ||
          idLower.endsWith('-bb') ||
          rawGroup.contains('alive-in-jesus') ||
          rawPath.contains('/resources/$lang/aij/') ||
          rawPath.contains('/aij/') ||
          titleLower.contains('yaq') ||
          titleLower.contains('baby') ||
          titleLower.contains('primary') ||
          titleLower.contains('kindergarten') ||
          titleLower.contains('beginner');

      if (!looksAij) continue;

      final normalized = _resourceToQuarterlyJson(node, lang);
      if ((normalized['id'] as String).isEmpty) continue;
      if ((normalized['title'] as String).trim().isEmpty) {
        final fallbackTitle = rawTitle.trim().isEmpty ? rawId : rawTitle;
        normalized['title'] = fallbackTitle;
      }
      discovered[normalized['id'] as String] = Quarterly.fromJson(normalized);
    }

    return discovered.values.toList();
  }

  List<Quarterly> _parseAijV3IndexFeed(dynamic rawData, String lang) {
    dynamic payload = rawData;
    if (payload is String) {
      if (_looksLikeHtml(payload)) return const <Quarterly>[];
      payload = json.decode(payload);
    }
    if (payload is! Map) return const <Quarterly>[];

    final groups = payload['groups'];
    if (groups is! List) return const <Quarterly>[];

    final out = <String, Quarterly>{};
    for (final groupNode in groups) {
      if (groupNode is! Map) continue;
      final resources = groupNode['resources'];
      if (resources is! List) continue;

      for (final resourceNode in resources) {
        if (resourceNode is! Map) continue;
        final node = Map<String, dynamic>.from(resourceNode);
        final name = (node['name'] ?? '').toString().trim();
        final index = (node['index'] ?? '').toString().trim();
        final title = (node['title'] ?? node['markdownTitle'] ?? '')
            .toString()
            .trim();
        final description = (node['description'] ?? node['introduction'] ?? '')
            .toString();
        final subtitle = (node['subtitle'] ?? '').toString();

        String? cover;
        final covers = node['covers'];
        if (covers is Map) {
          cover =
              (covers['portrait'] ?? covers['square'] ?? covers['landscape'])
                  ?.toString();
        }
        cover ??= '';

        final slug = name.isNotEmpty
            ? name
            : _extractQuarterlyIdFromPath(index, lang);
        if (slug.isEmpty || title.isEmpty) continue;

        final group = _inferAijGroupFromIdAndTitle(
          slug.toLowerCase(),
          title.toLowerCase(),
        );
        final humanDate = _humanDateFromQuarterId(slug);
        final normalizedId = '$lang/$slug';

        out[normalizedId] = Quarterly(
          id: normalizedId,
          title: title,
          description: description.isNotEmpty ? description : subtitle,
          group: group,
          humanDate: humanDate,
          coverUrl: _normalizeResourceCoverUrl(cover, lang: lang, id: slug),
        );
      }
    }

    return out.values.toList();
  }

  Map<String, dynamic> _resourceToQuarterlyJson(
    Map<String, dynamic> data,
    String lang,
  ) {
    final rawPathOrUrl =
        (data['path'] ?? data['url'] ?? data['href'] ?? data['link'] ?? '')
            .toString();
    final idRaw =
        (data['id'] ??
                data['index'] ??
                data['slug'] ??
                _extractQuarterlyIdFromPath(rawPathOrUrl, lang))
            .toString()
            .trim();
    final normalizedPathParts = idRaw
        .replaceAll(RegExp(r'^/+|/+$'), '')
        .split('/')
        .where((p) => p.isNotEmpty)
        .toList();
    final slug = normalizedPathParts.isEmpty ? '' : normalizedPathParts.last;
    final normalizedId = idRaw.startsWith('$lang/') || idRaw.startsWith('en/')
        ? idRaw
        : slug.isNotEmpty
        ? '$lang/$slug'
        : '';

    final title = (data['title'] ?? data['name'] ?? '').toString();
    final description = (data['description'] ?? data['subtitle'] ?? '')
        .toString();
    final humanDate = (data['human_date'] ?? data['date'] ?? '').toString();
    final rawCover = (data['cover'] ?? data['image'] ?? '').toString();
    final cover = _normalizeResourceCoverUrl(
      rawCover,
      lang: lang,
      id: slug.isNotEmpty ? slug : idRaw,
    );
    final groupRaw =
        (data['group'] ??
                (data['quarterly_group'] is Map
                    ? data['quarterly_group']['name']
                    : data['quarterly_group']) ??
                '')
            .toString();
    var group = _normalizeGroupValue(groupRaw);
    final idLower = (slug.isNotEmpty ? slug : idRaw).toLowerCase();
    final titleLower = title.toLowerCase();
    if (group.isEmpty) {
      if (idLower.contains('aijpr') ||
          idLower.contains('-pr-tg') ||
          idLower.endsWith('-pr') ||
          titleLower.contains('primary')) {
        group = 'alive-in-jesus.-primary';
      } else if (idLower.contains('aijkd') ||
          idLower.contains('-kd-tg') ||
          idLower.endsWith('-kd') ||
          titleLower.contains('kindergarten')) {
        group = 'alive-in-jesus.-kindergarten';
      } else if (idLower.contains('aijbg') ||
          idLower.contains('-bg-tg') ||
          idLower.endsWith('-bg') ||
          titleLower.contains('beginner')) {
        group = 'alive-in-jesus.-beginner';
      } else if (idLower.contains('aijbb') ||
          idLower.endsWith('-bb') ||
          titleLower.contains('baby')) {
        group = 'alive-in-jesus.-babies';
      }
    }

    return {
      'id': normalizedId,
      'title': title,
      'description': description,
      'human_date': humanDate,
      'cover': cover,
      'group': group,
    };
  }

  String _normalizeGroupValue(String raw) {
    if (raw.isEmpty) return '';
    return raw.trim().toLowerCase().replaceAll(' ', '-');
  }

  void _upsertQuarterly(Map<String, Quarterly> target, Quarterly candidate) {
    final existing = target[candidate.id];
    if (existing == null) {
      target[candidate.id] = candidate;
      return;
    }

    final existingTitle = existing.title.toLowerCase();
    final candidateTitle = candidate.title.toLowerCase();
    final existingLooksLikeV3Cover = existing.coverUrl.contains(
      'resources-assets.adventech.io',
    );
    final candidateLooksLikeV3Cover = candidate.coverUrl.contains(
      'resources-assets.adventech.io',
    );
    final existingLooksGeneric =
        existingTitle.contains('year a quarter') &&
        !existingTitle.contains('yaq');
    final candidateLooksSpecific = candidateTitle.contains('yaq');

    if (existingLooksLikeV3Cover && !candidateLooksLikeV3Cover) {
      return;
    }
    if (existingLooksGeneric && candidateLooksSpecific) {
      target[candidate.id] = candidate;
      return;
    }
    if (existing.title.trim().isEmpty && candidate.title.trim().isNotEmpty) {
      target[candidate.id] = candidate;
      return;
    }
    if (existing.coverUrl.trim().isEmpty &&
        candidate.coverUrl.trim().isNotEmpty) {
      target[candidate.id] = candidate;
      return;
    }
    if (!existingLooksLikeV3Cover && candidateLooksLikeV3Cover) {
      target[candidate.id] = candidate;
      return;
    }
  }

  bool _looksLikeHtml(String body) {
    final trimmed = body.trimLeft();
    return trimmed.startsWith('<!doctype html') ||
        trimmed.startsWith('<html') ||
        trimmed.startsWith('<');
  }

  Quarterly _buildSyntheticAijQuarterly({
    required String lang,
    required String id,
  }) {
    final title = _explicitAijTitles[id] ?? _syntheticAijTitle(id);
    final group = _inferAijGroupFromIdAndTitle(
      id.toLowerCase(),
      title.toLowerCase(),
    );
    final humanDate = _humanDateFromQuarterId(id);
    final cover = _syntheticCoverForId(lang: lang, id: id);

    return Quarterly(
      id: '$lang/$id',
      title: title,
      description: '',
      group: group,
      humanDate: humanDate,
      coverUrl: cover,
    );
  }

  String _syntheticAijTitle(String idRaw) {
    final id = idRaw.toLowerCase().split('/').last;
    final match = RegExp(r'^(\d{4})-(\d{2})-').firstMatch(id);
    final quarter = int.tryParse(match?.group(2) ?? '') ?? 0;
    final qLabel = quarter > 0 ? 'YAQ$quarter' : 'YAQ';

    if (id.endsWith('-pr-tg')) return 'Teacher $qLabel: Primary';
    if (id.endsWith('-pr')) return 'Student $qLabel: Primary';
    if (id.endsWith('-kd-tg')) return 'Teacher $qLabel: Kindergarten';
    if (id.endsWith('-kd')) return 'Student $qLabel: Kindergarten';
    if (id.endsWith('-bg-tg')) return 'Teacher $qLabel: Beginner';
    if (id.endsWith('-bg')) return 'Student $qLabel: Beginner';
    if (id.endsWith('-bb')) return 'Babies';
    return idRaw;
  }

  String _syntheticCoverForId({required String lang, required String id}) {
    final lower = id.toLowerCase();
    final explicit = _expectedAijCoverById(lang: lang, id: id);
    if (explicit != null) return explicit;

    if (lower.contains('aij') ||
        lower.contains('zaij') ||
        lower.contains('yaij')) {
      return 'https://sabbath-school.adventech.io/resources/$lang/aij/$id/cover.png';
    }
    if (lower.contains('bb')) {
      return 'https://sabbath-school.adventech.io/resources/$lang/aij/$id/cover.png';
    }

    return '';
  }

  String _normalizeResourceCoverUrl(
    String rawCover, {
    required String lang,
    required String id,
  }) {
    final cover = rawCover.trim();
    if (cover.isEmpty) return _syntheticCoverForId(lang: lang, id: id);

    String normalized = cover;
    if (cover.startsWith('//')) {
      normalized = 'https:$cover';
    } else if (cover.startsWith('/')) {
      normalized = 'https://sabbath-school.adventech.io$cover';
    } else if (!cover.startsWith('http://') && !cover.startsWith('https://')) {
      normalized =
          'https://sabbath-school.adventech.io/resources/$lang/aij/$id/$cover';
    }

    if (_looksLikeImageUrl(normalized)) return normalized;
    return _syntheticCoverForId(lang: lang, id: id);
  }

  String? _expectedAijCoverById({required String lang, required String id}) {
    final slug = id.toLowerCase().split('/').last;
    switch (slug) {
      case '2026-01-zaijprsg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr/assets/cover.png';
      case '2026-01-yaijprtgtg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr-tg/assets/cover.png';
      case '2026-01-zaijkdsg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd/assets/cover.png';
      case '2026-01-yaijkdtgtg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd-tg/assets/cover.png';
      case '2026-01-pr':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr/assets/cover.png';
      case '2026-01-pr-tg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-pr-tg/assets/cover.png';
      case '2026-01-kd':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd/assets/cover.png';
      case '2026-01-kd-tg':
        return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/2026-01-kd-tg/assets/cover.png';
      default:
        final direct = RegExp(r'^\d{4}-\d{2}-(pr|pr-tg|kd|kd-tg|bg|bg-tg)$');
        if (direct.hasMatch(slug)) {
          return 'https://sabbath-school-resources-assets.adventech.io/$lang/aij/$slug/assets/cover.png';
        }
        return null;
    }
  }

  bool _looksLikeImageUrl(String url) {
    if (url.isEmpty) return false;
    final lower = url.toLowerCase().split('?').first;
    return lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.contains('/cover.');
  }

  String _inferAijGroupFromIdAndTitle(String id, String title) {
    if (id.contains('aijpr') ||
        id.contains('-pr-tg') ||
        id.endsWith('-pr') ||
        title.contains('primary')) {
      return 'alive-in-jesus.-primary';
    }
    if (id.contains('aijkd') ||
        id.contains('-kd-tg') ||
        id.endsWith('-kd') ||
        title.contains('kindergarten')) {
      return 'alive-in-jesus.-kindergarten';
    }
    if (id.contains('aijbg') ||
        id.contains('-bg-tg') ||
        id.endsWith('-bg') ||
        title.contains('beginner')) {
      return 'alive-in-jesus.-beginner';
    }
    if (id.contains('aijbb') || id.endsWith('-bb') || title.contains('baby')) {
      return 'alive-in-jesus.-babies';
    }
    return '';
  }

  String _humanDateFromQuarterId(String id) {
    final match = RegExp(r'(\d{4})-(\d{2})').firstMatch(id.toLowerCase());
    if (match == null) return '';

    final year = match.group(1) ?? '';
    final quarter = match.group(2) ?? '';
    switch (quarter) {
      case '01':
        return 'January · February · March $year';
      case '02':
        return 'April · May · June $year';
      case '03':
        return 'July · August · September $year';
      case '04':
        return 'October · November · December $year';
      default:
        return year;
    }
  }

  String _extractQuarterlyIdFromPath(String raw, String lang) {
    final value = raw.trim();
    if (value.isEmpty) return '';

    final normalized = value.split('?').first.toLowerCase();

    final aijPath = RegExp(r'/resources/[a-z]{2}/aij/(\d{4}-\d{2}-[a-z0-9-]+)');
    final aijMatch = aijPath.firstMatch(normalized);
    if (aijMatch != null) return aijMatch.group(1) ?? '';

    final aijApiPath = RegExp(
      r'/api/v[12]/[a-z]{2}/resources/aij/(\d{4}-\d{2}-[a-z0-9-]+)',
    );
    final aijApiMatch = aijApiPath.firstMatch(normalized);
    if (aijApiMatch != null) return aijApiMatch.group(1) ?? '';

    final quarterlyApiPath = RegExp(
      r'/api/v[12]/[a-z]{2}/quarterlies/(\d{4}-\d{2}-[a-z0-9-]+)',
    );
    final quarterlyApiMatch = quarterlyApiPath.firstMatch(normalized);
    if (quarterlyApiMatch != null) return quarterlyApiMatch.group(1) ?? '';

    final directTail = RegExp(r'(\d{4}-\d{2}-[a-z0-9-]+)(?:/index\.json)?/?$');
    final directTailMatch = directTail.firstMatch(normalized);
    if (directTailMatch != null) return directTailMatch.group(1) ?? '';

    return '';
  }

  List<Map<String, dynamic>> _collectMapNodes(dynamic node) {
    final out = <Map<String, dynamic>>[];

    void walk(dynamic value) {
      if (value is Map) {
        final mapped = Map<String, dynamic>.from(value);
        out.add(mapped);
        for (final v in mapped.values) {
          walk(v);
        }
      } else if (value is List) {
        for (final v in value) {
          walk(v);
        }
      }
    }

    walk(node);
    return out;
  }

  List<String> _recentQuarterCodes() {
    DateTime quarterStart(DateTime d) {
      final quarterMonth = (((d.month - 1) ~/ 3) * 3) + 1;
      return DateTime(d.year, quarterMonth, 1);
    }

    DateTime shiftQuarter(DateTime qStart, int delta) {
      return DateTime(qStart.year, qStart.month + (delta * 3), 1);
    }

    String code(DateTime qStart) {
      final q = ((qStart.month - 1) ~/ 3) + 1;
      return '${qStart.year}-${q.toString().padLeft(2, '0')}';
    }

    final now = DateTime.now();
    final current = quarterStart(now);
    final previous = shiftQuarter(current, -1);
    final twoBack = shiftQuarter(current, -2);

    return {code(current), code(previous), code(twoBack)}.toList();
  }

  // 4. FETCH LESSONS
  Future<List<Lesson>> fetchLessons(
    String quarterlyId, {
    String language = 'en',
  }) async {
    final cleanId = _cleanQuarterlyIdForLanguage(quarterlyId, language);
    final cacheKey =
        '$_lessonsListCachePrefix${_cacheSafe(language)}_${_cacheSafe(cleanId)}';
    final cached = await _readLessonsListCache(cacheKey);
    if (cached.isNotEmpty) {
      unawaited(
        _refreshLessonsListCache(
          quarterlyId: quarterlyId,
          language: language,
          cacheKey: cacheKey,
        ),
      );
      return cached;
    }

    try {
      final fresh = await _fetchLessonsFromNetwork(cleanId, language: language);
      if (fresh.isNotEmpty) {
        await _writeLessonsListCache(cacheKey, fresh);
      }
      return fresh;
    } catch (e) {
      if (language != 'en') {
        debugPrint("🔄 Falling back to English lessons...");
        final englishLessons = await fetchLessons(quarterlyId, language: 'en');
        if (englishLessons.isNotEmpty) {
          await _writeLessonsListCache(cacheKey, englishLessons);
        }
        return englishLessons;
      }
      debugPrint("❌ Error: $e");
      rethrow;
    }
  }

  Future<List<Lesson>> _fetchLessonsFromNetwork(
    String cleanId, {
    required String language,
  }) async {
    final String url =
        "https://sabbath-school.adventech.io/api/v1/$language/quarterlies/$cleanId/index.json";

    debugPrint("📡 Fetching lessons from: $url");

    final response = await http
        .get(Uri.parse(url))
        .timeout(const Duration(seconds: 18));

    if (response.body.trim().startsWith('<')) {
      debugPrint(
        "❌ Received HTML instead of JSON. Language '$language' might be missing.",
      );
      throw Exception("Invalid content format.");
    }

    if (response.statusCode != 200) {
      throw Exception('Failed to load lessons');
    }

    final rawData = json.decode(response.body);
    final data = Map<String, dynamic>.from(rawData as Map);

    return (data['lessons'] as List? ?? [])
        .whereType<Map>()
        .map((json) => Lesson.fromJson(Map<String, dynamic>.from(json)))
        .toList();
  }

  Future<void> _refreshLessonsListCache({
    required String quarterlyId,
    required String language,
    required String cacheKey,
  }) async {
    try {
      final cleanId = _cleanQuarterlyIdForLanguage(quarterlyId, language);
      var fresh = await _fetchLessonsFromNetwork(cleanId, language: language);
      if (fresh.isEmpty && language != 'en') {
        fresh = await _fetchLessonsFromNetwork(
          _cleanQuarterlyIdForLanguage(quarterlyId, 'en'),
          language: 'en',
        );
      }
      if (fresh.isNotEmpty) {
        await _writeLessonsListCache(cacheKey, fresh);
      }
    } catch (e) {
      debugPrint("Lesson list background refresh skipped: $e");
    }
  }

  String _cleanQuarterlyIdForLanguage(String quarterlyId, String language) {
    String cleanId = quarterlyId.contains('/')
        ? quarterlyId.split('/').last
        : quarterlyId;

    if (cleanId.startsWith('$language-')) {
      cleanId = cleanId.substring(language.length + 1);
    } else if (cleanId.startsWith('en-')) {
      cleanId = cleanId.substring(3);
    }

    return cleanId;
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
    } catch (e) {
      debugPrint("Lesson list cache read skipped: $e");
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
    } catch (e) {
      debugPrint("Lesson list cache write skipped: $e");
    }
  }

  // 5. FETCH QUARTERLY DETAILS
  Future<Map<String, dynamic>?> fetchQuarterlyDetailsWithFallback(
    String id,
  ) async {
    final cacheKey = '$_quarterlyDetailsCachePrefix${_cacheSafe(id)}';
    final cached = await _readQuarterlyDetailsCache(cacheKey);
    if (cached != null) {
      unawaited(_refreshQuarterlyDetailsCache(id: id, cacheKey: cacheKey));
      return cached;
    }

    final fresh = await _fetchQuarterlyDetailsFromNetwork(id);
    if (fresh != null) {
      await _writeQuarterlyDetailsCache(cacheKey, fresh);
    }
    return fresh;
  }

  Future<Map<String, dynamic>?> _fetchQuarterlyDetailsFromNetwork(
    String id,
  ) async {
    final client = http.Client();
    try {
      final urls = <String>[
        '$_publicApi/en/quarterlies/$id/index.json',
        '$_publicApi/en/resources/aij/$id/index.json',
        '$_publicApi/resources/en/aij/$id/index.json',
        '$_publicApi/en/resources/$id/index.json',
        '$_publicApi/resources/en/$id/index.json',
        'https://sabbath-school.adventech.io/api/v1/en/quarterlies/$id/index.json',
        'https://sabbath-school.adventech.io/api/v1/en/resources/aij/$id/index.json',
        'https://sabbath-school.adventech.io/api/v1/resources/en/aij/$id/index.json',
        'https://sabbath-school.adventech.io/resources/en/aij/$id/index.json',
      ];

      for (final url in urls) {
        log("📡 Fetching details: $url");
        final response = await client.get(Uri.parse(url));

        if (response.statusCode != 200) continue;
        if (_looksLikeHtml(response.body)) continue;

        dynamic payload;
        try {
          payload = json.decode(response.body);
        } catch (_) {
          continue;
        }

        if (payload is Map<String, dynamic>) {
          return payload;
        }
        if (payload is Map) {
          return Map<String, dynamic>.from(payload);
        }
      }
    } catch (e) {
      log("Failed to fetch details: $e");
    } finally {
      client.close();
    }
    return null;
  }

  Future<void> _refreshQuarterlyDetailsCache({
    required String id,
    required String cacheKey,
  }) async {
    try {
      final fresh = await _fetchQuarterlyDetailsFromNetwork(id);
      if (fresh != null) {
        await _writeQuarterlyDetailsCache(cacheKey, fresh);
      }
    } catch (_) {
      // Keep existing cached data if refresh fails.
    }
  }

  Future<Map<String, dynamic>?> _readQuarterlyDetailsCache(String key) async {
    if (_runtimeQuarterlyDetailsCache.containsKey(key)) {
      return _runtimeQuarterlyDetailsCache[key];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final parsed = Map<String, dynamic>.from(decoded);
      if (parsed.isNotEmpty) {
        _runtimeQuarterlyDetailsCache[key] = parsed;
      }
      return parsed;
    } catch (e) {
      debugPrint("Quarterly details cache read skipped: $e");
      return null;
    }
  }

  Future<void> _writeQuarterlyDetailsCache(
    String key,
    Map<String, dynamic> details,
  ) async {
    try {
      _runtimeQuarterlyDetailsCache[key] = Map<String, dynamic>.from(details);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(key, jsonEncode(details));
      await prefs.setInt(
        '${key}_updated_at',
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (e) {
      debugPrint("Quarterly details cache write skipped: $e");
    }
  }

  Future<LessonContent> fetchLessonContent(
    String index, {
    String language = 'en',
  }) async {
    // 1. THE NUCLEAR STRIKE: Force replace "en/" with the chosen "language/"
    // This takes "en/2026-01/03/01" and forces it to "sw/2026-01/03/01"
    String fixedIndex = index;
    if (index.startsWith('en/')) {
      fixedIndex = index.replaceFirst('en/', '$language/');
    } else if (!index.startsWith('$language/')) {
      // If it doesn't start with the right language, prepend it
      fixedIndex = '$language/$index';
    }

    // 2. LOG IT SO WE CAN SEE THE ATTACK
    debugPrint("🎯 FORCE OVERRIDE: Original [$index] -> Target [$fixedIndex]");

    final cacheKey = '$_lessonContentCachePrefix${_cacheSafe(fixedIndex)}';
    final cached = await _readLessonContentCache(cacheKey);
    if (_hasReadableLessonContent(cached)) {
      unawaited(
        _refreshLessonContentCache(
          fixedIndex: fixedIndex,
          cacheKey: cacheKey,
          cached: cached,
        ),
      );
      return cached!;
    }

    final fresh = await _fetchLessonContentFromNetwork(fixedIndex);
    if (_hasReadableLessonContent(fresh)) {
      await _writeLessonContentCache(cacheKey, fresh!);
      return fresh;
    }

    if (language != 'en') {
      debugPrint(
        "🔄 $language missing at this path, falling back to English...",
      );
      return fetchLessonContent(index, language: 'en');
    }
    return LessonContent(days: [], title: "Content Unavailable");
  }

  Future<void> _refreshLessonContentCache({
    required String fixedIndex,
    required String cacheKey,
    LessonContent? cached,
  }) async {
    try {
      final fresh = await _fetchLessonContentFromNetwork(fixedIndex);
      if (!_hasReadableLessonContent(fresh)) return;
      await _writeLessonContentCache(
        cacheKey,
        _withCachedAdditionalReading(fresh!, cached),
      );
    } catch (e) {
      debugPrint("Lesson content background refresh skipped: $e");
    }
  }

  Future<LessonContent?> _fetchLessonContentFromNetwork(
    String fixedIndex,
  ) async {
    // Try v2 first because Adventech exposes the selected EGW quotes and
    // lesson-level PDF metadata there, then fall back to v1 for older feeds.
    List<String> parts = fixedIndex.split('/');
    final candidateUrls = <String>[];
    for (final apiVersion in const ['v2', 'v1']) {
      final baseUrl = "https://sabbath-school.adventech.io/api/$apiVersion";
      if (parts.length >= 4) {
        candidateUrls.add(
          "$baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/days/${parts[3]}/read/index.json",
        );
      } else if (parts.length == 3) {
        candidateUrls.add(
          "$baseUrl/${parts[0]}/quarterlies/${parts[1]}/lessons/${parts[2]}/index.json",
        );
      }
    }

    for (final url in candidateUrls) {
      try {
        debugPrint("🚀 [ATTEMPTING URL] $url");
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 18));

        final body = response.body.trim();
        if (response.statusCode != 200 ||
            body.isEmpty ||
            body.startsWith('<')) {
          continue;
        }

        return LessonContent.fromJson(json.decode(response.body));
      } catch (e) {
        debugPrint("⚠️ Lesson content request failed for $url: $e");
        continue;
      }
    }

    return null;
  }

  Future<LessonContent?> _readLessonContentCache(String key) async {
    if (_runtimeLessonContentCache.containsKey(key)) {
      return _runtimeLessonContentCache[key];
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;

      final content = LessonContent.fromJson(
        Map<String, dynamic>.from(decoded),
      );
      if (_hasReadableLessonContent(content)) {
        _runtimeLessonContentCache[key] = content;
      }
      return content;
    } catch (e) {
      debugPrint("Lesson content cache read skipped: $e");
      return null;
    }
  }

  Future<void> _writeLessonContentCache(
    String key,
    LessonContent content,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _runtimeLessonContentCache[key] = content;
      await prefs.setString(key, jsonEncode(content.toJson()));
    } catch (e) {
      debugPrint("Lesson content cache write skipped: $e");
    }
  }

  bool _hasReadableLessonContent(LessonContent? content) {
    if (content == null) return false;
    final hasDays = content.days?.isNotEmpty ?? false;
    final hasContent = content.content?.trim().isNotEmpty ?? false;
    final hasPdf = content.pdf?.trim().isNotEmpty ?? false;
    return hasDays || hasContent || hasPdf;
  }

  LessonContent _withCachedAdditionalReading(
    LessonContent fresh,
    LessonContent? cached,
  ) {
    return LessonContent(
      lesson: fresh.lesson ?? cached?.lesson,
      days: _mergeCachedDayAdditionalReadings(fresh.days, cached?.days),
      id: fresh.id ?? cached?.id,
      title: fresh.title ?? cached?.title,
      subtitle: fresh.subtitle ?? cached?.subtitle,
      date: fresh.date ?? cached?.date,
      content: fresh.content ?? cached?.content,
      additionalReading: _firstNonEmptyHtml(
        fresh.additionalReading,
        cached?.additionalReading,
      ),
      index: fresh.index ?? cached?.index,
      cover: fresh.cover ?? cached?.cover,
      pdf: fresh.pdf ?? cached?.pdf,
    );
  }

  List<Day>? _mergeCachedDayAdditionalReadings(
    List<Day>? freshDays,
    List<Day>? cachedDays,
  ) {
    if (freshDays == null) return cachedDays;
    if (freshDays.isEmpty) return cachedDays ?? freshDays;

    final cachedByKey = <String, Day>{};
    for (final day in cachedDays ?? const <Day>[]) {
      cachedByKey[_dayCacheKey(day)] = day;
    }

    return freshDays.map((day) {
      final cached = cachedByKey[_dayCacheKey(day)];
      final additionalReading = _firstNonEmptyHtml(
        day.additionalReading,
        cached?.additionalReading,
      );
      if (additionalReading == day.additionalReading) return day;
      return Day(
        id: day.id,
        index: day.index,
        title: day.title,
        date: day.date,
        content: day.content,
        additionalReading: additionalReading,
        bible: day.bible,
      );
    }).toList();
  }

  String _dayCacheKey(Day day) {
    final id = day.id.trim();
    if (id.isNotEmpty) return id;
    final index = day.index.trim();
    if (index.isNotEmpty) return index;
    return '${day.date}|${day.title}';
  }

  String? _firstNonEmptyHtml(String? first, String? second) {
    final firstTrimmed = first?.trim();
    if (firstTrimmed != null && firstTrimmed.isNotEmpty) return firstTrimmed;
    final secondTrimmed = second?.trim();
    if (secondTrimmed != null && secondTrimmed.isNotEmpty) {
      return secondTrimmed;
    }
    return null;
  }
}
