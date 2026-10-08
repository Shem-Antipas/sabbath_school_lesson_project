import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../models/mission_quarterly.dart';
import 'mission_archive_parser.dart';
import 'pdf_lesson_cache_service.dart';

class MissionQuarterlyService {
  static const String sdrcAdultUrl =
      'http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/mission-story-archive.htm';
  static const String sdrcChildrenUrl =
      'http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/childrens-mission-story-archive.htm';
  static const String adultUrl =
      'https://adventistmission.org/mission-awareness/mission-quarterlies/youth-and-adult/articles';
  static const String childrenUrl =
      'https://adventistmission.org/mission-awareness/mission-quarterlies/children/articles';
  static const String _legacyAdultUrl =
      'https://am.adventistmission.org/mq-adult';
  static const String _legacyChildrenUrl =
      'https://am.adventistmission.org/mq-children';
  static const String _assetRoot = 'assets/content/mission_quarterly/';
  static const String _libraryCacheBox = 'mission_quarterly_cache';
  static const String _libraryCacheKey =
      'mission_quarterly_library_v5_manifest';
  static const String _remoteLibraryStoragePath =
      'mission_quarterly/library.json';
  static const String _storyContentCachePrefix = 'mission_story_content_';
  // v3: earlier versions could persist generic "Week N Mission Story"
  // fallback topics, permanently hiding the real TOC.
  static const String _topicsCachePrefix = 'mission_quarterly_topics_v3_';
  // Keep in sync with MissionQuarterlyPdfCacheService's cache folder.
  static const String _pdfCacheFolderName = 'mission_quarterly_pdfs';
  static const Map<String, String> _missionPageHeaders = {
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36',
  };
  static const Map<String, String> pdfRequestHeaders = {
    'Accept': 'application/pdf,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'User-Agent':
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
        'AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36',
  };

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  fetchLibrary({bool forceRefresh = false}) async {
    final bundled = await _loadBundledLibrary();
    final cached = await _readCachedLibrary();
    final fallback = _mergeLibraries(bundled, cached);

    // Cache-first: once anything has been loaded, return it immediately so
    // the library works offline and opens instantly, and refresh the cache
    // in the background. Pull-to-refresh passes forceRefresh to wait on the
    // network instead.
    if (!forceRefresh && _hasCachedLibrary(fallback)) {
      unawaited(_refreshLibraryCacheInBackground(fallback));
      return _sortLibrary(fallback);
    }

    try {
      final fresh = await _fetchLibraryFromNetwork();
      if (_hasCachedLibrary(fresh)) {
        final merged = _mergeLibraries(fallback, fresh);
        await _writeCachedLibrary(merged);
        return merged;
      }
    } catch (e) {
      debugPrint('MissionQuarterlyService library fetch failed: $e');
      if (!_hasCachedLibrary(fallback)) rethrow;
    }

    return _sortLibrary(fallback);
  }

  Future<void> _refreshLibraryCacheInBackground(
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> fallback,
  ) async {
    try {
      final fresh = await _fetchLibraryFromNetwork();
      if (!_hasCachedLibrary(fresh)) return;
      await _writeCachedLibrary(_mergeLibraries(fallback, fresh));
    } catch (e) {
      debugPrint('Mission library background refresh skipped: $e');
    }
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _fetchLibraryFromNetwork() async {
    final results = await Future.wait([
      _fetchLibraryFromRemoteManifest(),
      _fetchLibraryFromSdrcArchives(),
    ]);
    final fresh = _mergeLibraries(results[0], results[1]);
    if (!_hasCachedLibrary(fresh)) {
      throw Exception('No Mission Quarterly stories returned from source');
    }
    return fresh;
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _fetchLibraryFromSdrcArchives() async {
    const parser = MissionArchiveParser();

    Future<List<MissionQuarterlyIssue>> fetchArchive(
      String url,
      MissionQuarterlyAudience audience,
    ) async {
      try {
        final response = await _getMissionHtml(url);
        final rawHtml = utf8.decode(response.bodyBytes, allowMalformed: true);
        if (_isSecurityCheckpointHtml(rawHtml) ||
            rawHtml.toLowerCase().contains('<title>not acceptable!</title>')) {
          throw Exception('Archive request was blocked by the source server');
        }
        return parser.parse(
          rawHtml: rawHtml,
          listingUrl: url,
          audience: audience,
        );
      } catch (e) {
        debugPrint('Mission SDRC archive fetch skipped ($url): $e');
        return const <MissionQuarterlyIssue>[];
      }
    }

    final results = await Future.wait([
      fetchArchive(sdrcAdultUrl, MissionQuarterlyAudience.adultYouth),
      fetchArchive(sdrcChildrenUrl, MissionQuarterlyAudience.children),
    ]);
    final adult = results[0].isNotEmpty
        ? results[0]
        : await _fetchIssuesForAudience(
            MissionQuarterlyAudience.adultYouth,
            adultUrl,
            fallbackUrl: _legacyAdultUrl,
          );
    final children = results[1].isNotEmpty
        ? results[1]
        : await _fetchIssuesForAudience(
            MissionQuarterlyAudience.children,
            childrenUrl,
            fallbackUrl: _legacyChildrenUrl,
          );
    return _sortLibrary({
      MissionQuarterlyAudience.adultYouth: adult,
      MissionQuarterlyAudience.children: children,
    });
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _fetchLibraryFromRemoteManifest() async {
    try {
      final bytes = await FirebaseStorage.instance
          .ref(_remoteLibraryStoragePath)
          .getData(8 * 1024 * 1024)
          .timeout(const Duration(seconds: 8));
      if (bytes == null || bytes.isEmpty) return const {};

      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) return const {};

      return _libraryFromDecodedMap(decoded);
    } catch (e) {
      debugPrint('Mission remote manifest fetch skipped: $e');
      return const {};
    }
  }

  Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>
  _libraryFromDecodedMap(Map<dynamic, dynamic> decoded) {
    List<MissionQuarterlyIssue> parseList(
      MissionQuarterlyAudience audience,
      dynamic value,
    ) {
      if (value is! List) return const <MissionQuarterlyIssue>[];
      return value
          .whereType<Map>()
          .map((item) => _issueFromJson(audience, item))
          .whereType<MissionQuarterlyIssue>()
          .toList();
    }

    final adultRaw =
        decoded['adultYouth'] ?? decoded['adult'] ?? decoded['youthAdult'];
    final childrenRaw = decoded['children'];

    return _sortLibrary({
      MissionQuarterlyAudience.adultYouth: parseList(
        MissionQuarterlyAudience.adultYouth,
        adultRaw,
      ),
      MissionQuarterlyAudience.children: parseList(
        MissionQuarterlyAudience.children,
        childrenRaw,
      ),
    });
  }

  static final Map<String, List<MissionQuarterlyTopic>> _tocCache = {};
  static final Map<String, Uint8List?> _coverImageCache = {};

  Future<Uint8List?> fetchIssueCoverImage(MissionQuarterlyIssue issue) async {
    if (issue.localCoverPath.trim().isNotEmpty ||
        issue.coverUrl.trim().isNotEmpty) {
      return null;
    }

    final pdfUrl = issue.effectivePdfUrl.trim();
    if (pdfUrl.isEmpty) return null;

    if (_coverImageCache.containsKey(pdfUrl)) {
      return _coverImageCache[pdfUrl];
    }

    try {
      final cached = await _readCachedCoverImage(issue);
      if (cached != null && cached.isNotEmpty) {
        _coverImageCache[pdfUrl] = cached;
        return cached;
      }

      final partialResponse = await http.get(
        Uri.parse(pdfUrl),
        headers: const {...pdfRequestHeaders, 'Range': 'bytes=0-3200000'},
      );
      if ((partialResponse.statusCode == 200 ||
              partialResponse.statusCode == 206) &&
          partialResponse.bodyBytes.isNotEmpty) {
        final partialImage = await _extractLikelyCoverImage(
          partialResponse.bodyBytes,
        );
        if (partialImage != null && partialImage.isNotEmpty) {
          _coverImageCache[pdfUrl] = partialImage;
          await _writeCachedCoverImage(issue, partialImage);
          return partialImage;
        }
      }

      final fullResponse = await http.get(
        Uri.parse(pdfUrl),
        headers: pdfRequestHeaders,
      );
      if (fullResponse.statusCode != 200 || fullResponse.bodyBytes.isEmpty) {
        return null;
      }

      final image = await _extractLikelyCoverImage(fullResponse.bodyBytes);
      _coverImageCache[pdfUrl] = image;
      if (image != null && image.isNotEmpty) {
        await _writeCachedCoverImage(issue, image);
      }
      return image;
    } catch (e) {
      debugPrint('Mission cover extraction failed: $e');
      return null;
    }
  }

  Future<List<MissionQuarterlyTopic>> fetchTopicsForIssue(
    MissionQuarterlyIssue issue,
  ) async {
    final pdfUrl = issue.effectivePdfUrl.trim();
    if (_tocCache.containsKey(pdfUrl)) {
      final sanitized = _usableMissionTopics(_tocCache[pdfUrl]!, issue);
      _tocCache[pdfUrl] = sanitized;
      return sanitized;
    }

    final cached = await _readCachedTopics(issue);
    if (cached.isNotEmpty) {
      final sanitized = _usableMissionTopics(cached, issue);
      if (sanitized.isNotEmpty) {
        _tocCache[pdfUrl] = sanitized;
        unawaited(_refreshTopicCache(issue));
        return sanitized;
      }
    }

    try {
      final fresh = _usableMissionTopics(
        await _fetchTopicsFromNetwork(issue),
        issue,
      );
      if (fresh.isNotEmpty) {
        _tocCache[pdfUrl] = fresh;
        // Never persist generic fallback topics — they would hide the real
        // TOC for all future launches.
        if (!_isGenericFallbackTopics(fresh)) {
          await _writeCachedTopics(issue, fresh);
        }
      }
      return fresh;
    } catch (e) {
      debugPrint('Mission TOC parse failed: $e');
      return const <MissionQuarterlyTopic>[];
    }
  }

  /// Returns the issue's quarter PDF bytes, using the on-disk PDF cache so a
  /// previously downloaded issue never has to be fetched again.
  Future<Uint8List?> _loadIssuePdfBytes(MissionQuarterlyIssue issue) async {
    final url = issue.effectivePdfUrl.trim();
    if (url.isEmpty) return null;
    try {
      final file = await PdfLessonCacheService(
        cacheFolderName: _pdfCacheFolderName,
      ).getCachedOrDownload(url, headers: pdfRequestHeaders);
      return await file.readAsBytes();
    } catch (e) {
      debugPrint('Mission TOC pdf bytes unavailable: $e');
      return null;
    }
  }

  static final RegExp _genericFallbackTopicPattern = RegExp(
    r'^Week\s+\d+\s+Mission Story$',
    caseSensitive: false,
  );

  bool _isGenericFallbackTopics(List<MissionQuarterlyTopic> topics) {
    if (topics.isEmpty) return false;
    return topics.every(
      (topic) => _genericFallbackTopicPattern.hasMatch(topic.title.trim()),
    );
  }

  Future<void> _refreshTopicCache(MissionQuarterlyIssue issue) async {
    try {
      final fresh = _usableMissionTopics(
        await _fetchTopicsFromNetwork(issue),
        issue,
      );
      if (fresh.isEmpty) return;
      _tocCache[issue.effectivePdfUrl.trim()] = fresh;
      if (!_isGenericFallbackTopics(fresh)) {
        await _writeCachedTopics(issue, fresh);
      }
    } catch (e) {
      debugPrint('Mission TOC background refresh skipped: $e');
    }
  }

  Future<List<MissionQuarterlyTopic>> _fetchTopicsFromNetwork(
    MissionQuarterlyIssue issue,
  ) async {
    try {
      final fromSource = await _fetchTopicsFromSourcePage(issue);
      final cleanSource = _usableMissionTopics(
        fromSource,
        issue,
        allowFallback: false,
      );
      if (cleanSource.isNotEmpty) {
        return cleanSource;
      }

      final fromStories = _topicsFromIssueStories(issue);
      if (fromStories.isNotEmpty) {
        return fromStories;
      }

      // The quarter PDF is downloaded once and cached on disk — subsequent
      // TOC reads (and the reader itself) reuse the cached file offline.
      final pdfBytes = await _loadIssuePdfBytes(issue);
      if (pdfBytes == null || pdfBytes.isEmpty) {
        return const <MissionQuarterlyTopic>[];
      }

      final PdfDocument doc = PdfDocument(inputBytes: pdfBytes);
      final PdfTextExtractor extractor = PdfTextExtractor(doc);
      final int pageCount = doc.pages.count;
      final int scanEnd = pageCount > 0
          ? (pageCount - 1 < 8 ? pageCount - 1 : 8)
          : 0;
      String scanText = '';
      if (pageCount > 0) {
        scanText = extractor.extractText(
          startPageIndex: 0,
          endPageIndex: scanEnd,
        );
      }
      doc.dispose();

      final parsed = _usableMissionTopics(
        _parseTopicsFromExtractedText(scanText),
        issue,
        allowFallback: false,
      );
      if (parsed.isNotEmpty) return parsed;

      return _fallbackWeeklyTopicsForIssue(issue);
    } catch (e) {
      debugPrint('Mission TOC parse failed: $e');
      return _fallbackWeeklyTopicsForIssue(issue);
    }
  }

  Future<List<MissionQuarterlyIssue>> _fetchIssuesForAudience(
    MissionQuarterlyAudience audience,
    String landingUrl, {
    String fallbackUrl = '',
  }) async {
    try {
      final primary = await _fetchIssuesFromListing(audience, landingUrl);
      if (primary.isNotEmpty) return primary;
    } catch (e) {
      debugPrint('MissionQuarterlyService primary error ($landingUrl): $e');
    }

    if (fallbackUrl.trim().isNotEmpty) {
      try {
        final fallback = await _fetchIssuesFromListing(audience, fallbackUrl);
        if (fallback.isNotEmpty) return fallback;
      } catch (e) {
        debugPrint('MissionQuarterlyService fallback error ($fallbackUrl): $e');
      }
    }

    return _fallbackIssuesForAudience(audience);
  }

  Future<List<MissionQuarterlyIssue>> _fetchIssuesFromListing(
    MissionQuarterlyAudience audience,
    String landingUrl,
  ) async {
    final listingResponse = await http
        .get(Uri.parse(landingUrl), headers: _missionPageHeaders)
        .timeout(const Duration(seconds: 18));
    if (listingResponse.statusCode != 200 ||
        listingResponse.bodyBytes.isEmpty) {
      throw Exception(
        'Failed to load mission listing (${listingResponse.statusCode})',
      );
    }

    final rawListingHtml = utf8.decode(listingResponse.bodyBytes);
    if (_isSecurityCheckpointHtml(rawListingHtml)) {
      throw Exception('Mission listing blocked by security checkpoint');
    }

    final listingDoc = html_parser.parse(rawListingHtml);
    const fromKey = (2025 * 10) + 1; // Q1 2025
    final now = DateTime.now();
    final currentQuarter = ((now.month - 1) ~/ 3) + 1;
    final toKey = (now.year * 10) + currentQuarter;

    final stories = _extractStoriesFromListing(
      audience: audience,
      listingUrl: landingUrl,
      doc: listingDoc,
    );

    if (stories.isEmpty) {
      final articleUrls = await _crawlMissionArticleUrls(landingUrl);
      for (final url in articleUrls) {
        final story = await _fetchStoryFromArticle(audience, url);
        if (story == null) continue;
        final key = (story.year * 10) + story.quarter;
        if (key < fromKey || key > toKey) continue;
        stories.add(story);
      }
    }

    return _issuesFromStories(
      audience: audience,
      landingUrl: landingUrl,
      stories: stories.where((story) {
        final key = (story.year * 10) + story.quarter;
        return key >= fromKey && key <= toKey;
      }).toList(),
    );
  }

  List<MissionQuarterlyIssue> _fallbackIssuesForAudience(
    MissionQuarterlyAudience audience,
  ) {
    return const <MissionQuarterlyIssue>[];
  }

  List<MissionQuarterlyIssue> _issuesFromStories({
    required MissionQuarterlyAudience audience,
    required String landingUrl,
    required List<MissionQuarterlyStory> stories,
  }) {
    final grouped = <String, List<MissionQuarterlyStory>>{};
    for (final story in stories) {
      final key = '${story.year}-Q${story.quarter}';
      grouped.putIfAbsent(key, () => <MissionQuarterlyStory>[]).add(story);
    }

    final out = <MissionQuarterlyIssue>[];
    for (final entry in grouped.entries) {
      final quarterStories = entry.value
        ..sort((a, b) {
          final byDate = a.date.compareTo(b.date);
          if (byDate != 0) return byDate;
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
        });

      final first = quarterStories.first;
      final normalizedStories = <MissionQuarterlyStory>[];
      for (var i = 0; i < quarterStories.length && i < 13; i++) {
        final story = quarterStories[i];
        normalizedStories.add(
          MissionQuarterlyStory(
            id: '${_quarterIssueId(story.year, story.quarter, audience)}-week-${(i + 1).toString().padLeft(2, '0')}',
            year: story.year,
            quarter: story.quarter,
            audience: audience,
            weekNumber: i + 1,
            title: story.title,
            date: story.date,
            slug: story.slug,
            sourceUrl: story.sourceUrl,
            filePath: story.filePath,
            pdfUrl: story.pdfUrl,
            localPdfPath: story.localPdfPath,
            heroImageUrl: story.heroImageUrl,
            localHeroImagePath: story.localHeroImagePath,
            markdownContent: story.markdownContent,
            originalHtmlBackup: story.originalHtmlBackup,
            createdAt: story.createdAt,
            updatedAt: DateTime.now().toIso8601String(),
          ),
        );
      }

      out.add(
        MissionQuarterlyIssue(
          audience: audience,
          id: _quarterIssueId(first.year, first.quarter, audience),
          title: _missionQuarterTitle(first.year, first.quarter, audience),
          year: first.year,
          quarter: first.quarter,
          humanDate: _humanDate(first.year, first.quarter),
          sourceUrl: landingUrl,
          coverUrl: normalizedStories
              .map((story) => story.heroImageUrl)
              .firstWhere((url) => url.trim().isNotEmpty, orElse: () => ''),
          stories: normalizedStories,
        ),
      );
    }

    out.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return out;
  }

  List<MissionQuarterlyStory> _extractStoriesFromListing({
    required MissionQuarterlyAudience audience,
    required String listingUrl,
    required dom.Document doc,
  }) {
    final body = doc.body;
    if (body == null) return const <MissionQuarterlyStory>[];

    final nodes = body.querySelectorAll('h1, h2, h3, h4, p, li, a').toList();
    final stories = <MissionQuarterlyStory>[];
    final seen = <String>{};
    int? currentYear;

    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final text = _cleanMissionHtmlText(node.text);
      final headingQuarter = _parseQuarterHeading(text);
      if (headingQuarter != null) {
        currentYear = headingQuarter.year;
      }

      if (node.localName != 'a') continue;
      if (!_isMissionStoryAnchor(node, listingUrl)) continue;

      final title = text;
      final lowerTitle = title.toLowerCase();
      if (title.length < 3 ||
          lowerTitle == 'read more' ||
          lowerTitle.contains('download')) {
        continue;
      }

      final sourceUrl = _normalizedMissionUrl(
        _toAbsoluteUrl(node.attributes['href'] ?? '', listingUrl),
      );
      if (sourceUrl.isEmpty || !seen.add(sourceUrl)) continue;

      final date = _findListingStoryDate(
        nodes,
        i,
        listingUrl: listingUrl,
        currentYear: currentYear,
      );
      if (date == null) continue;

      final excerpt = _findListingStoryExcerpt(
        nodes,
        i,
        listingUrl: listingUrl,
      );
      final quarter = ((date.month - 1) ~/ 3) + 1;
      final now = DateTime.now().toIso8601String();

      stories.add(
        MissionQuarterlyStory(
          id: '',
          year: date.year,
          quarter: quarter,
          audience: audience,
          weekNumber: 0,
          title: title,
          date: _dateOnly(date),
          slug: _slugFromUrl(sourceUrl),
          sourceUrl: sourceUrl,
          filePath: '',
          markdownContent: excerpt,
          createdAt: now,
          updatedAt: now,
        ),
      );
    }

    stories.sort((a, b) {
      final byDate = a.date.compareTo(b.date);
      if (byDate != 0) return byDate;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return stories;
  }

  bool _isMissionStoryAnchor(dom.Element node, String baseUrl) {
    final absolute = _toAbsoluteUrl(node.attributes['href'] ?? '', baseUrl);
    final uri = Uri.tryParse(absolute);
    return uri != null && _isMissionStoryUrl(uri, baseUrl);
  }

  bool _isMissionStoryUrl(Uri uri, String listingUrl) {
    final host = uri.host.toLowerCase();
    final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
    final listingPath = Uri.parse(
      listingUrl,
    ).path.replaceFirst(RegExp(r'/+$'), '');

    final isCanonicalHost =
        host == 'adventistmission.org' || host == 'www.adventistmission.org';
    final isCanonicalMissionStory =
        isCanonicalHost &&
        path.startsWith('$listingPath/') &&
        path != listingPath;

    final isLegacyMissionStory =
        host == 'am.adventistmission.org' &&
        RegExp(r'^/[ac]\d+$').hasMatch(path);

    return isCanonicalMissionStory || isLegacyMissionStory;
  }

  String _normalizedMissionUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null) return '';
    return uri.replace(fragment: '').toString();
  }

  bool _isSecurityCheckpointHtml(String rawHtml) {
    final lower = rawHtml.toLowerCase();
    return lower.contains('vercel security checkpoint') ||
        lower.contains('/.well-known/vercel/security') ||
        lower.contains('we\'re verifying your browser') ||
        lower.contains('enable javascript to continue');
  }

  ({int year, int quarter})? _parseQuarterHeading(String value) {
    final match = RegExp(
      r'\b(1st|2nd|3rd|4th|first|second|third|fourth)\s+Quarter\s+(20\d{2})\b',
      caseSensitive: false,
    ).firstMatch(value);
    if (match == null) return null;

    final quarterText = (match.group(1) ?? '').toLowerCase();
    final quarter = switch (quarterText) {
      '1st' || 'first' => 1,
      '2nd' || 'second' => 2,
      '3rd' || 'third' => 3,
      '4th' || 'fourth' => 4,
      _ => 0,
    };
    final year = int.tryParse(match.group(2) ?? '');
    if (quarter <= 0 || year == null) return null;
    return (year: year, quarter: quarter);
  }

  DateTime? _findListingStoryDate(
    List<dom.Element> nodes,
    int storyIndex, {
    required String listingUrl,
    required int? currentYear,
  }) {
    for (
      var i = storyIndex + 1;
      i < nodes.length && i <= storyIndex + 10;
      i++
    ) {
      final node = nodes[i];
      final text = _cleanMissionHtmlText(node.text);
      if (text.isEmpty) continue;
      if (_parseQuarterHeading(text) != null) return null;
      if (i > storyIndex + 1 && _isMissionStoryAnchor(node, listingUrl)) {
        return null;
      }

      final parsed = _parseArticleDate(text);
      if (parsed != null) return parsed;

      final partial = _parseMonthDay(text, currentYear);
      if (partial != null) return partial;
    }
    return null;
  }

  String _findListingStoryExcerpt(
    List<dom.Element> nodes,
    int storyIndex, {
    required String listingUrl,
  }) {
    for (
      var i = storyIndex + 1;
      i < nodes.length && i <= storyIndex + 12;
      i++
    ) {
      final node = nodes[i];
      final text = _cleanMissionHtmlText(node.text);
      if (text.isEmpty) continue;
      if (_parseQuarterHeading(text) != null) break;
      if (i > storyIndex + 1 && _isMissionStoryAnchor(node, listingUrl)) break;

      final lower = text.toLowerCase();
      if (lower == 'read more' || lower.contains('download now')) continue;
      if (_parseArticleDate(text) != null ||
          _parseMonthDay(text, 2000) != null) {
        continue;
      }
      if (text.length >= 35) return text;
    }
    return '';
  }

  Future<List<String>> _crawlMissionArticleUrls(String listingUrl) async {
    final seenPages = <String>{};
    final pendingPages = <String>[listingUrl];
    final articleUrls = <String>{};
    final listingPath = Uri.parse(
      listingUrl,
    ).path.replaceFirst(RegExp(r'/+$'), '');

    while (pendingPages.isNotEmpty && seenPages.length < 6) {
      final pageUrl = pendingPages.removeAt(0);
      if (!seenPages.add(pageUrl)) continue;

      final response = await http
          .get(Uri.parse(pageUrl), headers: _missionPageHeaders)
          .timeout(const Duration(seconds: 18));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception(
          'Failed to load mission articles (${response.statusCode})',
        );
      }

      final rawHtml = utf8.decode(response.bodyBytes);
      if (_isSecurityCheckpointHtml(rawHtml)) {
        throw Exception('Mission articles blocked by security checkpoint');
      }

      final doc = html_parser.parse(rawHtml);
      for (final anchor in doc.querySelectorAll('a[href]')) {
        final href = (anchor.attributes['href'] ?? '').trim();
        final absolute = _toAbsoluteUrl(href, pageUrl);
        if (absolute.isEmpty) continue;
        final uri = Uri.tryParse(absolute);
        if (uri == null) continue;
        final path = uri.path.replaceFirst(RegExp(r'/+$'), '');
        final text = anchor.text.toLowerCase().trim();

        if (_isMissionStoryUrl(uri, listingUrl)) {
          articleUrls.add(uri.replace(fragment: '').toString());
          continue;
        }

        final isListingPage = path == listingPath;
        final looksPaged =
            uri.query.isNotEmpty ||
            text.contains('next') ||
            text.contains('older') ||
            text.contains('more');
        if (isListingPage && looksPaged) {
          final normalized = uri.replace(fragment: '').toString();
          if (!seenPages.contains(normalized) &&
              !pendingPages.contains(normalized)) {
            pendingPages.add(normalized);
          }
        }
      }
    }

    final out = articleUrls.toList()..sort();
    return out;
  }

  Future<MissionQuarterlyStory?> _fetchStoryFromArticle(
    MissionQuarterlyAudience audience,
    String url,
  ) async {
    try {
      final response = await http
          .get(Uri.parse(url), headers: _missionPageHeaders)
          .timeout(const Duration(seconds: 18));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return null;
      }

      final rawHtml = utf8.decode(response.bodyBytes);
      if (_isSecurityCheckpointHtml(rawHtml)) {
        throw Exception('Mission story blocked by security checkpoint');
      }

      final doc = html_parser.parse(rawHtml);
      final date = _extractArticleDate(doc, rawHtml, url);
      if (date == null) return null;

      final title = _extractArticleTitle(doc, rawHtml);
      if (title.trim().isEmpty) return null;

      final body = _extractArticleBody(doc);
      final markdown = _markdownFromMissionHtml(body);
      if (markdown.trim().length < 80) return null;

      final quarter = ((date.month - 1) ~/ 3) + 1;
      final heroImage = _extractArticleHeroImage(doc, rawHtml, url);
      return MissionQuarterlyStory(
        id: '',
        year: date.year,
        quarter: quarter,
        audience: audience,
        weekNumber: 0,
        title: title,
        date: _dateOnly(date),
        slug: _slugFromUrl(url),
        sourceUrl: url,
        filePath: '',
        heroImageUrl: heroImage,
        markdownContent: markdown,
        originalHtmlBackup: body.innerHtml.trim(),
        createdAt: DateTime.now().toIso8601String(),
        updatedAt: DateTime.now().toIso8601String(),
      );
    } catch (e) {
      debugPrint('Mission story fetch skipped ($url): $e');
      return null;
    }
  }

  DateTime? _extractArticleDate(
    dom.Document doc,
    String rawHtml,
    String sourceUrl,
  ) {
    for (final selector in const [
      'meta[property="article:published_time"]',
      'meta[name="date"]',
      'meta[name="pubdate"]',
    ]) {
      final value = doc.querySelector(selector)?.attributes['content'];
      final parsed = _parseArticleDate(value ?? '');
      if (parsed != null) return parsed;
    }

    for (final time in doc.querySelectorAll('time')) {
      final parsed =
          _parseArticleDate(time.attributes['datetime'] ?? '') ??
          _parseArticleDate(time.text);
      if (parsed != null) return parsed;
    }

    final scanEnd = rawHtml.length < 9000 ? rawHtml.length : 9000;
    final parsedFromHtml = _parseArticleDate(rawHtml.substring(0, scanEnd));
    if (parsedFromHtml != null) return parsedFromHtml;

    return _parseMissionSabbathDate(doc, rawHtml, sourceUrl);
  }

  DateTime? _parseArticleDate(String value) {
    final text = value.replaceAll('\u00a0', ' ');
    final iso = RegExp(r'(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
    if (iso != null) {
      return DateTime(
        int.parse(iso.group(1)!),
        int.parse(iso.group(2)!),
        int.parse(iso.group(3)!),
      );
    }

    final monthMatch = RegExp(
      r'(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2}),\s+(\d{4})',
      caseSensitive: false,
    ).firstMatch(text);
    if (monthMatch == null) return null;

    const months = {
      'january': 1,
      'february': 2,
      'march': 3,
      'april': 4,
      'may': 5,
      'june': 6,
      'july': 7,
      'august': 8,
      'september': 9,
      'october': 10,
      'november': 11,
      'december': 12,
    };
    final month = months[(monthMatch.group(1) ?? '').toLowerCase()];
    if (month == null) return null;
    return DateTime(
      int.parse(monthMatch.group(3)!),
      month,
      int.parse(monthMatch.group(2)!),
    );
  }

  DateTime? _parseMonthDay(String value, int? year) {
    if (year == null) return null;
    final text = value.replaceAll('\u00a0', ' ');
    final monthMatch = RegExp(
      r'(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2})(?!,\s*\d{4})',
      caseSensitive: false,
    ).firstMatch(text);
    if (monthMatch == null) return null;

    const months = {
      'january': 1,
      'february': 2,
      'march': 3,
      'april': 4,
      'may': 5,
      'june': 6,
      'july': 7,
      'august': 8,
      'september': 9,
      'october': 10,
      'november': 11,
      'december': 12,
    };
    final month = months[(monthMatch.group(1) ?? '').toLowerCase()];
    if (month == null) return null;
    return DateTime(year, month, int.parse(monthMatch.group(2)!));
  }

  DateTime? _parseMissionSabbathDate(
    dom.Document doc,
    String rawHtml,
    String sourceUrl,
  ) {
    final year =
        _yearFromMissionStoryUrl(sourceUrl) ?? _extractMissionYear(doc);
    if (year == null) return null;

    final text = _cleanMissionHtmlText(doc.body?.text ?? rawHtml);
    final match = RegExp(
      r'(?:story is for Sabbath|Sabbath),?\s+(January|February|March|April|May|June|July|August|September|October|November|December)\s+(\d{1,2})',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return null;

    const months = {
      'january': 1,
      'february': 2,
      'march': 3,
      'april': 4,
      'may': 5,
      'june': 6,
      'july': 7,
      'august': 8,
      'september': 9,
      'october': 10,
      'november': 11,
      'december': 12,
    };
    final month = months[(match.group(1) ?? '').toLowerCase()];
    if (month == null) return null;

    return DateTime(year, month, int.parse(match.group(2)!));
  }

  int? _yearFromMissionStoryUrl(String url) {
    final slug = _slugFromUrl(url);
    final match = RegExp(r'^[ac](\d{2})\d+$').firstMatch(slug);
    if (match == null) return null;
    return 2000 + int.parse(match.group(1)!);
  }

  int? _extractMissionYear(dom.Document doc) {
    final text = _cleanMissionHtmlText(doc.body?.text ?? '');
    final match = RegExp(r'\b(20\d{2})\b').firstMatch(text);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  String _extractArticleTitle(dom.Document doc, String rawHtml) {
    final metaTitle =
        doc.querySelector('meta[property="og:title"]')?.attributes['content'] ??
        doc.querySelector('meta[name="twitter:title"]')?.attributes['content'];
    final title = (metaTitle ?? doc.querySelector('h1')?.text ?? '')
        .replaceAll(RegExp(r'\s+\|\s+Adventist Mission.*$'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isNotEmpty) return title;
    return _cleanMissionHtmlText(doc.querySelector('title')?.text ?? '');
  }

  dom.Element _extractArticleBody(dom.Document doc) {
    final candidates = [
      ...doc.querySelectorAll('article'),
      ...doc.querySelectorAll('main'),
      if (doc.body != null) doc.body!,
    ];
    for (final candidate in candidates) {
      final text = candidate.text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.length > 120) return candidate;
    }
    return doc.body ?? dom.Element.tag('body');
  }

  String _extractArticleHeroImage(
    dom.Document doc,
    String rawHtml,
    String baseUrl,
  ) {
    final meta =
        doc.querySelector('meta[property="og:image"]')?.attributes['content'] ??
        doc.querySelector('meta[name="twitter:image"]')?.attributes['content'];
    if ((meta ?? '').trim().isNotEmpty) return _toAbsoluteUrl(meta!, baseUrl);
    final src = doc
        .querySelector('article img[src], main img[src]')
        ?.attributes['src'];
    return _toAbsoluteUrl(src ?? '', baseUrl);
  }

  String _markdownFromMissionHtml(dom.Element body) {
    final buffer = StringBuffer();
    for (final node in body.querySelectorAll(
      'h1, h2, h3, h4, p, blockquote, li, img',
    )) {
      final tag = node.localName ?? '';
      if (_isNoiseNode(node)) continue;

      if (tag == 'img') {
        final src = (node.attributes['src'] ?? '').trim();
        if (src.isEmpty) continue;
        final alt = _cleanMissionHtmlText(node.attributes['alt'] ?? '');
        buffer.writeln('\n![${alt.isEmpty ? 'Mission image' : alt}]($src)\n');
        continue;
      }

      final text = _cleanMissionHtmlText(node.text);
      if (text.isEmpty || _isMissionArticleNoise(text)) continue;

      if (tag == 'h1') {
        buffer.writeln('\n# $text\n');
      } else if (tag == 'h2' || tag == 'h3' || tag == 'h4') {
        buffer.writeln('\n## $text\n');
      } else if (tag == 'blockquote') {
        buffer.writeln('\n> $text\n');
      } else if (tag == 'li') {
        buffer.writeln('- $text');
      } else {
        buffer.writeln('\n$text\n');
      }
    }
    return buffer.toString().replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  bool _isNoiseNode(dom.Element node) {
    final marker = '${node.className} ${node.id}'.toLowerCase();
    return marker.contains('nav') ||
        marker.contains('menu') ||
        marker.contains('footer') ||
        marker.contains('share') ||
        marker.contains('social') ||
        marker.contains('newsletter') ||
        marker.contains('breadcrumb');
  }

  bool _isMissionArticleNoise(String text) {
    final lower = text.toLowerCase();
    return lower.contains('sign up for our newsletter') ||
        lower.contains('share this') ||
        lower == 'adventist mission' ||
        lower.contains('mission offering bank') ||
        lower.contains('download this issue');
  }

  String _cleanMissionHtmlText(String raw) {
    return raw.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _dateOnly(DateTime value) {
    return '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
  }

  String _slugFromUrl(String url) {
    final path = Uri.tryParse(url)?.path ?? '';
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    final slug = parts.isEmpty ? '' : parts.last;
    return slug
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9._-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
  }

  String _quarterIssueId(
    int year,
    int quarter,
    MissionQuarterlyAudience audience,
  ) {
    final category = audience == MissionQuarterlyAudience.children
        ? 'children'
        : 'youth-adult';
    return '$year-Q$quarter-$category';
  }

  String _missionQuarterTitle(
    int year,
    int quarter,
    MissionQuarterlyAudience audience,
  ) {
    final prefix = audience == MissionQuarterlyAudience.children
        ? 'Children’s'
        : 'Youth & Adult';
    return '$prefix Mission Quarterly $year Q$quarter';
  }

  bool _hasCachedLibrary(
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> data,
  ) {
    return (data[MissionQuarterlyAudience.adultYouth]?.isNotEmpty ?? false) ||
        (data[MissionQuarterlyAudience.children]?.isNotEmpty ?? false);
  }

  Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> _sortLibrary(
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> data,
  ) {
    return {
      MissionQuarterlyAudience.adultYouth: [
        ...(data[MissionQuarterlyAudience.adultYouth] ?? const []),
      ]..sort((a, b) => b.sortKey.compareTo(a.sortKey)),
      MissionQuarterlyAudience.children: [
        ...(data[MissionQuarterlyAudience.children] ?? const []),
      ]..sort((a, b) => b.sortKey.compareTo(a.sortKey)),
    };
  }

  Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> _mergeLibraries(
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> base,
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> incoming,
  ) {
    final merged = <MissionQuarterlyAudience, List<MissionQuarterlyIssue>>{};
    for (final audience in MissionQuarterlyAudience.values) {
      final byQuarter = <String, MissionQuarterlyIssue>{};
      for (final issue in base[audience] ?? const <MissionQuarterlyIssue>[]) {
        byQuarter['${issue.year}-Q${issue.quarter}'] = issue;
      }
      for (final issue
          in incoming[audience] ?? const <MissionQuarterlyIssue>[]) {
        final key = '${issue.year}-Q${issue.quarter}';
        final existing = byQuarter[key];
        byQuarter[key] = existing == null
            ? issue
            : _mergeIssue(existing, issue);
      }
      merged[audience] = byQuarter.values.toList();
    }
    return _sortLibrary(merged);
  }

  MissionQuarterlyIssue _mergeIssue(
    MissionQuarterlyIssue existing,
    MissionQuarterlyIssue incoming,
  ) {
    final storiesByWeek = <int, MissionQuarterlyStory>{
      for (final story in existing.stories) story.weekNumber: story,
    };
    for (final story in incoming.stories) {
      final cached = storiesByWeek[story.weekNumber];
      storiesByWeek[story.weekNumber] = cached == null
          ? story
          : _mergeStory(cached, story);
    }
    final stories = storiesByWeek.values.toList()
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));

    return MissionQuarterlyIssue(
      audience: incoming.audience,
      id: _prefer(incoming.id, existing.id),
      status: _prefer(incoming.status, existing.status),
      title: _prefer(incoming.title, existing.title),
      year: incoming.year,
      quarter: incoming.quarter,
      humanDate: _prefer(incoming.humanDate, existing.humanDate),
      pdfUrl: _prefer(incoming.pdfUrl, existing.pdfUrl),
      sourceUrl: _prefer(incoming.sourceUrl, existing.sourceUrl),
      coverUrl: _prefer(incoming.coverUrl, existing.coverUrl),
      localCoverPath: _prefer(incoming.localCoverPath, existing.localCoverPath),
      originalPdfUrl: _prefer(incoming.originalPdfUrl, existing.originalPdfUrl),
      originalPdfLocalPath: _prefer(
        incoming.originalPdfLocalPath,
        existing.originalPdfLocalPath,
      ),
      stories: stories,
    );
  }

  MissionQuarterlyStory _mergeStory(
    MissionQuarterlyStory existing,
    MissionQuarterlyStory incoming,
  ) {
    return MissionQuarterlyStory(
      id: _prefer(incoming.id, existing.id),
      year: incoming.year,
      quarter: incoming.quarter,
      audience: incoming.audience,
      weekNumber: incoming.weekNumber,
      title: _prefer(incoming.title, existing.title),
      date: _prefer(incoming.date, existing.date),
      slug: _prefer(incoming.slug, existing.slug),
      sourceUrl: _prefer(incoming.sourceUrl, existing.sourceUrl),
      filePath: _prefer(incoming.filePath, existing.filePath),
      pdfUrl: _prefer(incoming.pdfUrl, existing.pdfUrl),
      localPdfPath: _prefer(incoming.localPdfPath, existing.localPdfPath),
      heroImageUrl: _prefer(incoming.heroImageUrl, existing.heroImageUrl),
      localHeroImagePath: _prefer(
        incoming.localHeroImagePath,
        existing.localHeroImagePath,
      ),
      markdownContent: _prefer(
        incoming.markdownContent,
        existing.markdownContent,
      ),
      originalHtmlBackup: _prefer(
        incoming.originalHtmlBackup,
        existing.originalHtmlBackup,
      ),
      createdAt: _prefer(incoming.createdAt, existing.createdAt),
      updatedAt: _prefer(incoming.updatedAt, existing.updatedAt),
    );
  }

  String _prefer(String preferred, String fallback) {
    return preferred.trim().isNotEmpty ? preferred : fallback;
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _readCachedLibrary() async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final raw = box.get(_libraryCacheKey);
      if (raw == null) return const {};

      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return const {};

      return _libraryFromDecodedMap(decoded);
    } catch (e) {
      debugPrint('Mission library cache read skipped: $e');
      return const {};
    }
  }

  Future<void> _writeCachedLibrary(
    Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>> data,
  ) async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final payload = {
        'updatedAt': DateTime.now().toIso8601String(),
        'adultYouth': (data[MissionQuarterlyAudience.adultYouth] ?? const [])
            .map(_issueToJson)
            .toList(),
        'children': (data[MissionQuarterlyAudience.children] ?? const [])
            .map(_issueToJson)
            .toList(),
      };
      await box.put(_libraryCacheKey, jsonEncode(payload));
    } catch (e) {
      debugPrint('Mission library cache write skipped: $e');
    }
  }

  Map<String, dynamic> _issueToJson(MissionQuarterlyIssue issue) {
    return {
      'id': issue.effectiveId,
      'status': issue.status,
      'title': issue.title,
      'year': issue.year,
      'quarter': issue.quarter,
      'humanDate': issue.humanDate,
      'pdfUrl': issue.pdfUrl,
      'sourceUrl': issue.sourceUrl,
      'coverUrl': issue.coverUrl,
      'localCoverPath': issue.localCoverPath,
      'originalPdfUrl': issue.originalPdfUrl,
      'originalPdfLocalPath': issue.originalPdfLocalPath,
      'stories': issue.stories.map(_storyToJson).toList(),
    };
  }

  MissionQuarterlyIssue? _issueFromJson(
    MissionQuarterlyAudience audience,
    Map<dynamic, dynamic> raw,
  ) {
    final year = int.tryParse((raw['year'] ?? '').toString()) ?? 0;
    final quarter = int.tryParse((raw['quarter'] ?? '').toString()) ?? 0;
    final pdfUrl = (raw['pdfUrl'] ?? '').toString();
    if (year <= 0 || quarter <= 0) return null;
    return MissionQuarterlyIssue(
      audience: audience,
      id: (raw['id'] ?? '').toString(),
      status: (raw['status'] ?? 'published').toString(),
      title: (raw['title'] ?? _quarterTitle(year, quarter)).toString(),
      year: year,
      quarter: quarter,
      humanDate: (raw['humanDate'] ?? _humanDate(year, quarter)).toString(),
      pdfUrl: pdfUrl,
      sourceUrl: (raw['sourceUrl'] ?? pdfUrl).toString(),
      coverUrl: (raw['coverUrl'] ?? '').toString(),
      localCoverPath: (raw['localCoverPath'] ?? '').toString(),
      originalPdfUrl: (raw['originalPdfUrl'] ?? '').toString(),
      originalPdfLocalPath: (raw['originalPdfLocalPath'] ?? '').toString(),
      stories: _storiesFromJson(audience, year, quarter, raw['stories']),
    );
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _loadBundledLibrary() async {
    try {
      final manifestLibrary = await _loadBundledManifestLibrary();
      if (_hasCachedLibrary(manifestLibrary)) {
        return manifestLibrary;
      }

      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final quarterPaths =
          manifest
              .listAssets()
              .where(
                (path) =>
                    path.startsWith(_assetRoot) &&
                    path.endsWith('/quarter.yml'),
              )
              .toList()
            ..sort();

      final adult = <MissionQuarterlyIssue>[];
      final children = <MissionQuarterlyIssue>[];

      for (final path in quarterPaths) {
        final raw = await rootBundle.loadString(path);
        final issue = _issueFromQuarterYaml(path, raw);
        if (issue == null) continue;
        if (issue.audience == MissionQuarterlyAudience.children) {
          children.add(issue);
        } else {
          adult.add(issue);
        }
      }

      return _sortLibrary({
        MissionQuarterlyAudience.adultYouth: adult,
        MissionQuarterlyAudience.children: children,
      });
    } catch (e) {
      debugPrint('Mission bundled library load skipped: $e');
      return const {};
    }
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _loadBundledManifestLibrary() async {
    try {
      final raw = await rootBundle.loadString('${_assetRoot}library.json');
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const {};
      return _libraryFromDecodedMap(decoded);
    } catch (_) {
      return const {};
    }
  }

  MissionQuarterlyIssue? _issueFromQuarterYaml(String assetPath, String raw) {
    final yaml = _parseQuarterYaml(raw);
    final year = int.tryParse((yaml['year'] ?? '').toString()) ?? 0;
    final quarter = _parseQuarterValue((yaml['quarter'] ?? '').toString());
    final category = (yaml['category'] ?? '').toString();
    final audience = _audienceFromCategory(category);
    if (year <= 0 || quarter <= 0 || audience == null) return null;

    final baseDir = assetPath.substring(0, assetPath.lastIndexOf('/'));
    final id = (yaml['id'] ?? '').toString();
    final coverValue = (yaml['cover'] ?? '').toString().trim();
    final coverImageUrl = (yaml['coverImageUrl'] ?? '').toString().trim();
    final originalPdfUrl = (yaml['originalPdfUrl'] ?? '').toString().trim();
    final originalPdfLocalPath = (yaml['originalPdfLocalPath'] ?? '')
        .toString()
        .trim();
    final pdfUrl = (yaml['pdfUrl'] ?? originalPdfUrl).toString().trim();
    final stories = _storiesFromQuarterYaml(
      audience: audience,
      year: year,
      quarter: quarter,
      baseDir: baseDir,
      issueId: id,
      rawStories: yaml['stories'],
    );

    return MissionQuarterlyIssue(
      audience: audience,
      id: id,
      status: (yaml['status'] ?? 'published').toString(),
      title: (yaml['title'] ?? _quarterTitle(year, quarter)).toString(),
      year: year,
      quarter: quarter,
      humanDate: _humanDate(year, quarter),
      pdfUrl: pdfUrl,
      sourceUrl: (yaml['sourceUrl'] ?? '').toString(),
      coverUrl: coverImageUrl.isNotEmpty || _isRemoteUrl(coverValue)
          ? (coverImageUrl.isNotEmpty ? coverImageUrl : coverValue)
          : '',
      localCoverPath: coverValue.isNotEmpty && !_isRemoteUrl(coverValue)
          ? '$baseDir/$coverValue'
          : '',
      originalPdfUrl: originalPdfUrl,
      originalPdfLocalPath:
          originalPdfLocalPath.isNotEmpty && !_isRemoteUrl(originalPdfLocalPath)
          ? '$baseDir/$originalPdfLocalPath'
          : originalPdfLocalPath,
      stories: stories,
    );
  }

  List<MissionQuarterlyStory> _storiesFromQuarterYaml({
    required MissionQuarterlyAudience audience,
    required int year,
    required int quarter,
    required String baseDir,
    required String issueId,
    required dynamic rawStories,
  }) {
    if (rawStories is! List) return const <MissionQuarterlyStory>[];
    return rawStories
        .whereType<Map<String, String>>()
        .map((raw) {
          final week = int.tryParse((raw['week'] ?? '').toString()) ?? 0;
          final file = (raw['file'] ?? '').trim();
          final pdfUrl = (raw['pdfUrl'] ?? '').trim();
          final rawLocalPdf = (raw['localPdfPath'] ?? raw['pdfLocalPath'] ?? '')
              .trim();
          if (week <= 0 ||
              (file.isEmpty && pdfUrl.isEmpty && rawLocalPdf.isEmpty)) {
            return null;
          }
          final heroImage = (raw['heroImage'] ?? '').trim();
          final heroImageUrl = (raw['heroImageUrl'] ?? '').trim();
          return MissionQuarterlyStory(
            id:
                (raw['id'] ??
                        '$issueId-week-${week.toString().padLeft(2, '0')}')
                    .trim(),
            year: year,
            quarter: quarter,
            audience: audience,
            weekNumber: week,
            title: (raw['title'] ?? 'Week $week').trim(),
            date: (raw['date'] ?? '').trim(),
            slug: (raw['slug'] ?? '').trim(),
            sourceUrl: (raw['sourceUrl'] ?? '').trim(),
            filePath: file.isEmpty ? '' : '$baseDir/$file',
            pdfUrl: pdfUrl,
            localPdfPath: rawLocalPdf.isNotEmpty && !_isRemoteUrl(rawLocalPdf)
                ? '$baseDir/$rawLocalPdf'
                : rawLocalPdf,
            heroImageUrl: heroImageUrl.isNotEmpty
                ? heroImageUrl
                : _isRemoteUrl(heroImage)
                ? heroImage
                : '',
            localHeroImagePath: heroImage.isNotEmpty && !_isRemoteUrl(heroImage)
                ? '$baseDir/$heroImage'
                : '',
            createdAt: (raw['createdAt'] ?? '').trim(),
            updatedAt: (raw['updatedAt'] ?? '').trim(),
          );
        })
        .whereType<MissionQuarterlyStory>()
        .toList()
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
  }

  Future<MissionQuarterlyStoryContent> fetchStoryContent(
    MissionQuarterlyStory story,
  ) async {
    if (story.sourceUrl.trim().isNotEmpty) {
      final cached = await _readCachedStoryContent(story);
      if (cached != null) return cached;

      final fresh = await _fetchStoryFromArticle(
        story.audience,
        story.sourceUrl,
      );
      if (fresh != null && fresh.markdownContent.trim().isNotEmpty) {
        final content = MissionQuarterlyStoryContent(
          story: story,
          markdownContent: fresh.markdownContent,
          originalHtmlBackup: fresh.originalHtmlBackup,
        );
        await _writeCachedStoryContent(story, content);
        return content;
      }
    }

    if (story.markdownContent.trim().isNotEmpty) {
      return MissionQuarterlyStoryContent(
        story: story,
        markdownContent: story.markdownContent,
        originalHtmlBackup: story.originalHtmlBackup,
      );
    }

    if (story.filePath.trim().isEmpty) {
      throw Exception('Mission story content is not available yet.');
    }

    final raw = await rootBundle.loadString(story.filePath);
    final parsed = _parseMarkdownWithFrontmatter(raw);
    return MissionQuarterlyStoryContent(
      story: story,
      markdownContent: parsed.$1,
      originalHtmlBackup: parsed.$2,
    );
  }

  Future<MissionQuarterlyStoryContent?> _readCachedStoryContent(
    MissionQuarterlyStory story,
  ) async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final raw = box.get(_storyContentCacheKey(story));
      if (raw == null) return null;
      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return null;
      final markdown = (decoded['markdownContent'] ?? '').toString();
      if (markdown.trim().isEmpty) return null;
      return MissionQuarterlyStoryContent(
        story: story,
        markdownContent: markdown,
        originalHtmlBackup: (decoded['originalHtmlBackup'] ?? '').toString(),
      );
    } catch (e) {
      debugPrint('Mission story cache read skipped: $e');
      return null;
    }
  }

  Future<void> _writeCachedStoryContent(
    MissionQuarterlyStory story,
    MissionQuarterlyStoryContent content,
  ) async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      await box.put(
        _storyContentCacheKey(story),
        jsonEncode({
          'updatedAt': DateTime.now().toIso8601String(),
          'markdownContent': content.markdownContent,
          'originalHtmlBackup': content.originalHtmlBackup,
        }),
      );
    } catch (e) {
      debugPrint('Mission story cache write skipped: $e');
    }
  }

  String _storyContentCacheKey(MissionQuarterlyStory story) {
    final source = story.sourceUrl.trim().isNotEmpty
        ? story.sourceUrl.trim()
        : story.id;
    final encoded = base64Url.encode(utf8.encode(source));
    return '$_storyContentCachePrefix$encoded';
  }

  Map<String, dynamic> _parseQuarterYaml(String raw) {
    final out = <String, dynamic>{};
    final stories = <Map<String, String>>[];
    Map<String, String>? currentStory;
    var inStories = false;

    for (final originalLine in raw.split('\n')) {
      final line = originalLine.replaceAll('\r', '');
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;

      if (trimmed == 'stories:') {
        inStories = true;
        out['stories'] = stories;
        continue;
      }

      if (inStories) {
        if (trimmed.startsWith('- ')) {
          currentStory = <String, String>{};
          stories.add(currentStory);
          final rest = trimmed.substring(2).trim();
          if (rest.contains(':')) {
            final entry = _splitYamlEntry(rest);
            currentStory[entry.$1] = entry.$2;
          }
          continue;
        }

        if (line.startsWith(' ') && currentStory != null) {
          final entry = _splitYamlEntry(trimmed);
          if (entry.$1.isNotEmpty) currentStory[entry.$1] = entry.$2;
          continue;
        }

        inStories = false;
      }

      final entry = _splitYamlEntry(trimmed);
      if (entry.$1.isNotEmpty) out[entry.$1] = entry.$2;
    }

    out['stories'] = stories;
    return out;
  }

  (String, String) _splitYamlEntry(String line) {
    final index = line.indexOf(':');
    if (index < 0) return ('', '');
    final key = line.substring(0, index).trim();
    final rawValue = line.substring(index + 1).trim();
    return (key, _parseYamlScalar(rawValue));
  }

  String _parseYamlScalar(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == 'null') return '';
    if ((trimmed.startsWith('"') && trimmed.endsWith('"')) ||
        (trimmed.startsWith("'") && trimmed.endsWith("'"))) {
      try {
        if (trimmed.startsWith('"')) return jsonDecode(trimmed).toString();
        return trimmed.substring(1, trimmed.length - 1);
      } catch (_) {
        return trimmed.substring(1, trimmed.length - 1);
      }
    }
    return trimmed;
  }

  int _parseQuarterValue(String value) {
    final cleaned = value.trim().toUpperCase().replaceFirst('Q', '');
    final quarter = int.tryParse(cleaned) ?? 0;
    return quarter >= 1 && quarter <= 4 ? quarter : 0;
  }

  MissionQuarterlyAudience? _audienceFromCategory(String category) {
    final normalized = category.trim().toLowerCase().replaceAll('-', '_');
    if (normalized == 'children') return MissionQuarterlyAudience.children;
    if (normalized == 'youth_adult' ||
        normalized == 'adult_youth' ||
        normalized == 'youth_and_adult') {
      return MissionQuarterlyAudience.adultYouth;
    }
    return null;
  }

  bool _isRemoteUrl(String value) {
    final lower = value.trim().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  (String, String) _parseMarkdownWithFrontmatter(String raw) {
    final normalized = raw.replaceAll('\r\n', '\n');
    if (!normalized.startsWith('---\n')) return (normalized.trim(), '');

    final end = normalized.indexOf('\n---', 4);
    if (end < 0) return (normalized.trim(), '');

    final frontmatter = normalized.substring(4, end);
    final content = normalized.substring(end + 4).trim();
    var originalHtml = '';
    for (final line in frontmatter.split('\n')) {
      final entry = _splitYamlEntry(line.trim());
      if (entry.$1 == 'originalHtmlBackup') {
        originalHtml = entry.$2;
        break;
      }
    }
    return (content, originalHtml);
  }

  Map<String, dynamic> _storyToJson(MissionQuarterlyStory story) {
    return {
      'id': story.id,
      'year': story.year,
      'quarter': story.quarter,
      'category': story.audience == MissionQuarterlyAudience.children
          ? 'children'
          : 'youth_adult',
      'weekNumber': story.weekNumber,
      'title': story.title,
      'date': story.date,
      'slug': story.slug,
      'sourceUrl': story.sourceUrl,
      'filePath': story.filePath,
      'pdfUrl': story.pdfUrl,
      'localPdfPath': story.localPdfPath,
      'heroImageUrl': story.heroImageUrl,
      'localHeroImagePath': story.localHeroImagePath,
      'markdownContent': story.markdownContent,
      'originalHtmlBackup': story.originalHtmlBackup,
      'createdAt': story.createdAt,
      'updatedAt': story.updatedAt,
    };
  }

  List<MissionQuarterlyStory> _storiesFromJson(
    MissionQuarterlyAudience audience,
    int year,
    int quarter,
    dynamic rawStories,
  ) {
    if (rawStories is! List) return const <MissionQuarterlyStory>[];
    return rawStories
        .whereType<Map>()
        .map((raw) {
          final week =
              int.tryParse(
                (raw['weekNumber'] ?? raw['week'] ?? '').toString(),
              ) ??
              0;
          final filePath = (raw['filePath'] ?? '').toString();
          final pdfUrl = (raw['pdfUrl'] ?? '').toString();
          final localPdfPath =
              (raw['localPdfPath'] ?? raw['pdfLocalPath'] ?? '').toString();
          final markdownContent = (raw['markdownContent'] ?? '').toString();
          if (week <= 0 ||
              (filePath.isEmpty &&
                  markdownContent.trim().isEmpty &&
                  pdfUrl.isEmpty &&
                  localPdfPath.isEmpty)) {
            return null;
          }
          return MissionQuarterlyStory(
            id: (raw['id'] ?? '').toString(),
            year: int.tryParse((raw['year'] ?? '').toString()) ?? year,
            quarter: int.tryParse((raw['quarter'] ?? '').toString()) ?? quarter,
            audience: audience,
            weekNumber: week,
            title: (raw['title'] ?? 'Week $week').toString(),
            date: (raw['date'] ?? '').toString(),
            slug: (raw['slug'] ?? '').toString(),
            sourceUrl: (raw['sourceUrl'] ?? '').toString(),
            filePath: filePath,
            pdfUrl: pdfUrl,
            localPdfPath: localPdfPath,
            heroImageUrl: (raw['heroImageUrl'] ?? '').toString(),
            localHeroImagePath: (raw['localHeroImagePath'] ?? '').toString(),
            markdownContent: markdownContent,
            originalHtmlBackup: (raw['originalHtmlBackup'] ?? '').toString(),
            createdAt: (raw['createdAt'] ?? '').toString(),
            updatedAt: (raw['updatedAt'] ?? '').toString(),
          );
        })
        .whereType<MissionQuarterlyStory>()
        .toList()
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
  }

  Future<List<MissionQuarterlyTopic>> _readCachedTopics(
    MissionQuarterlyIssue issue,
  ) async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final raw = box.get(_topicsCacheKey(issue));
      if (raw == null) return const <MissionQuarterlyTopic>[];

      final decoded = raw is String ? jsonDecode(raw) : raw;
      final rawTopics = decoded is Map ? decoded['topics'] : decoded;
      if (rawTopics is! List) return const <MissionQuarterlyTopic>[];

      return rawTopics
          .whereType<Map>()
          .map(_topicFromJson)
          .whereType<MissionQuarterlyTopic>()
          .toList();
    } catch (e) {
      debugPrint('Mission topics cache read skipped: $e');
      return const <MissionQuarterlyTopic>[];
    }
  }

  Future<void> _writeCachedTopics(
    MissionQuarterlyIssue issue,
    List<MissionQuarterlyTopic> topics,
  ) async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final payload = {
        'updatedAt': DateTime.now().toIso8601String(),
        'issue': _issueToJson(issue),
        'topics': topics.map(_topicToJson).toList(),
      };
      await box.put(_topicsCacheKey(issue), jsonEncode(payload));
    } catch (e) {
      debugPrint('Mission topics cache write skipped: $e');
    }
  }

  String _topicsCacheKey(MissionQuarterlyIssue issue) {
    return '$_topicsCachePrefix${_cacheSafe(issue.effectivePdfUrl)}';
  }

  Map<String, dynamic> _topicToJson(MissionQuarterlyTopic topic) {
    return {
      'title': topic.title,
      'page': topic.page,
      'subtitle': topic.subtitle,
    };
  }

  MissionQuarterlyTopic? _topicFromJson(Map<dynamic, dynamic> raw) {
    final page = int.tryParse((raw['page'] ?? '').toString()) ?? 0;
    final title = (raw['title'] ?? '').toString();
    if (page <= 0 || title.trim().isEmpty) return null;
    return MissionQuarterlyTopic(
      title: title,
      page: page,
      subtitle: (raw['subtitle'] ?? '').toString(),
    );
  }

  String _cacheSafe(String value) {
    return value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9._-]'), '_');
  }

  Future<List<MissionQuarterlyTopic>> _fetchTopicsFromSourcePage(
    MissionQuarterlyIssue issue,
  ) async {
    final sourceUrl = issue.sourceUrl.trim();
    if (sourceUrl.isEmpty || !sourceUrl.startsWith('http')) {
      return const <MissionQuarterlyTopic>[];
    }
    if (Uri.tryParse(sourceUrl)?.path.toLowerCase().endsWith('.pdf') ?? false) {
      return const <MissionQuarterlyTopic>[];
    }

    try {
      final response = await _getMissionHtml(sourceUrl);

      final body = utf8.decode(response.bodyBytes);
      final doc = html_parser.parse(body);
      final topics = <MissionQuarterlyTopic>[];
      final seen = <String>{};

      final storiesFromQuarterSection = _parseStoriesFromQuarterSection(
        doc,
        issue,
      );
      if (storiesFromQuarterSection.isNotEmpty) {
        return _orderedMissionTopics(storiesFromQuarterSection);
      }

      void addTopic({
        required String title,
        required int page,
        String subtitle = '',
      }) {
        final cleanTitle = _cleanMissionTopicTitle(title);
        final cleanSubtitle = subtitle.trim();
        if (cleanTitle.isEmpty || page <= 0) return;
        if (_isMissionOfferingBankText(cleanTitle)) return;
        if (_isBadMissionTopicTitle(cleanTitle)) return;
        final key = '$page|${cleanTitle.toLowerCase()}';
        if (!seen.add(key)) return;
        topics.add(
          MissionQuarterlyTopic(
            title: cleanTitle,
            page: page,
            subtitle: cleanSubtitle,
          ),
        );
      }

      final candidates = <dom.Element>[
        ...doc.querySelectorAll('li'),
        ...doc.querySelectorAll('a'),
        ...doc.querySelectorAll('p'),
      ];

      for (final node in candidates) {
        final text = node.text
            .replaceAll('\u00a0', ' ')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (text.isEmpty || _isMissionOfferingBankText(text)) continue;

        final href = (node.attributes['href'] ?? '').trim();
        if (_isMissionOfferingBankUrl(href)) continue;
        final pageFromHref = _pageFromHref(href);

        final withDate = RegExp(
          r'^\s*(\d{1,3})\s+(.+?)\s+\|\s+(.+)$',
        ).firstMatch(text);
        if (withDate != null) {
          final page = int.tryParse(withDate.group(1) ?? '') ?? 0;
          final title = (withDate.group(2) ?? '').trim();
          final subtitle = (withDate.group(3) ?? '').trim();
          addTopic(title: title, page: page, subtitle: subtitle);
          continue;
        }

        final withLeadingPage = RegExp(
          r'^\s*(\d{1,3})[\s\-\)\.:]+(.+)$',
        ).firstMatch(text);
        if (withLeadingPage != null) {
          final page = int.tryParse(withLeadingPage.group(1) ?? '') ?? 0;
          final title = (withLeadingPage.group(2) ?? '').trim();
          addTopic(title: title, page: page);
          continue;
        }

        if (pageFromHref > 0) {
          addTopic(title: text, page: pageFromHref);
        }
      }

      return _orderedMissionTopics(topics);
    } on SocketException catch (e) {
      debugPrint('Mission source TOC network unavailable ($sourceUrl): $e');
      return const <MissionQuarterlyTopic>[];
    } catch (e) {
      debugPrint('Mission source TOC fetch skipped ($sourceUrl): $e');
      return const <MissionQuarterlyTopic>[];
    }
  }

  Future<http.Response> _getMissionHtml(String url) async {
    Object? lastError;
    for (final candidate in _missionUrlCandidates(url)) {
      try {
        final response = await http
            .get(Uri.parse(candidate), headers: _missionPageHeaders)
            .timeout(const Duration(seconds: 12));
        if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
          return response;
        }
        lastError = Exception('HTTP ${response.statusCode} for $candidate');
      } catch (e) {
        lastError = e;
      }
    }
    throw Exception(lastError ?? 'No reachable mission source for $url');
  }

  List<String> _missionUrlCandidates(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return const <String>[];

    final candidates = <String>[];
    void add(String value) {
      if (value.trim().isEmpty) return;
      if (!candidates.contains(value)) candidates.add(value);
    }

    if (trimmed.startsWith('http://')) {
      add(trimmed.replaceFirst('http://', 'https://'));
    }
    add(trimmed);
    if (trimmed.startsWith('https://')) {
      add(trimmed.replaceFirst('https://', 'http://'));
    }
    return candidates;
  }

  List<MissionQuarterlyTopic> _parseStoriesFromQuarterSection(
    dom.Document doc,
    MissionQuarterlyIssue issue,
  ) {
    final body = doc.body;
    if (body == null) return const <MissionQuarterlyTopic>[];

    final topicNodes = <MissionQuarterlyTopic>[];
    final flatNodes = body.querySelectorAll('h1, h2, h3, h4, p, a');
    bool inTargetQuarter = false;
    int syntheticPage = 4;

    String? pendingTitle;
    String? pendingDate;

    void flushPending() {
      final title = pendingTitle?.trim() ?? '';
      if (title.isEmpty) return;
      if (_isBadMissionTopicTitle(title) || _isMissionOfferingBankText(title)) {
        pendingTitle = null;
        pendingDate = null;
        return;
      }
      topicNodes.add(
        MissionQuarterlyTopic(
          title: title,
          page: syntheticPage,
          subtitle: pendingDate?.trim() ?? '',
        ),
      );
      syntheticPage += 2;
      pendingTitle = null;
      pendingDate = null;
    }

    for (final node in flatNodes) {
      final text = node.text
          .replaceAll('\u00a0', ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (text.isEmpty) continue;

      final quarter = _parseQuarterLabel(text);
      if (quarter != null) {
        flushPending();
        inTargetQuarter =
            quarter.$1 == issue.year && quarter.$2 == issue.quarter;
        continue;
      }

      if (!inTargetQuarter) continue;
      final lower = text.toLowerCase();
      if (lower.contains('archive of older issues') ||
          lower.contains('portuguese version') ||
          lower.contains('spanish version') ||
          lower.contains('bahasa version') ||
          lower.contains('download now') ||
          lower.contains('download this issue') ||
          lower.contains('view story list')) {
        flushPending();
        if (lower.contains('archive of older issues')) break;
        continue;
      }

      if (node.localName == 'h2' ||
          node.localName == 'h3' ||
          node.localName == 'h4') {
        final anchor = node.querySelector('a[href]');
        final title = _cleanMissionTopicTitle(anchor?.text ?? text);
        if (title.isEmpty ||
            _isBadMissionTopicTitle(title) ||
            _isMissionOfferingBankText(title)) {
          continue;
        }
        flushPending();
        pendingTitle = title;
        pendingDate = null;
        continue;
      }

      if (pendingTitle != null && _looksLikeMissionDate(text)) {
        pendingDate = text;
        flushPending();
      }
    }

    flushPending();
    return topicNodes;
  }

  List<MissionQuarterlyTopic> _topicsFromIssueStories(
    MissionQuarterlyIssue issue,
  ) {
    if (issue.stories.isEmpty) return const <MissionQuarterlyTopic>[];

    final topics = <MissionQuarterlyTopic>[];
    for (final story in issue.stories) {
      final title = story.title.trim();
      if (title.isEmpty ||
          _isBadMissionTopicTitle(title) ||
          _isMissionOfferingBankText(title)) {
        continue;
      }
      final week = story.weekNumber <= 0
          ? topics.length + 1
          : story.weekNumber;
      topics.add(
        MissionQuarterlyTopic(
          title: title,
          page: 4 + ((week - 1) * 2),
          subtitle: _formatMissionStoryDate(story.date),
        ),
      );
    }

    return _orderedMissionTopics(topics);
  }

  List<MissionQuarterlyTopic> _fallbackWeeklyTopicsForIssue(
    MissionQuarterlyIssue issue,
  ) {
    if (!issue.hasOriginalPdf && issue.stories.isEmpty) {
      return const <MissionQuarterlyTopic>[];
    }

    final topics = <MissionQuarterlyTopic>[];
    for (var week = 1; week <= 13; week++) {
      final date = _sabbathDateForMissionWeek(
        issue.year,
        issue.quarter,
        week,
      );
      topics.add(
        MissionQuarterlyTopic(
          title: 'Week $week Mission Story',
          page: 4 + ((week - 1) * 2),
          subtitle: DateFormat('MMMM d, yyyy').format(date),
        ),
      );
    }
    return topics;
  }

  List<MissionQuarterlyTopic> _usableMissionTopics(
    List<MissionQuarterlyTopic> topics,
    MissionQuarterlyIssue issue, {
    bool allowFallback = true,
  }) {
    final clean = _orderedMissionTopics(
      topics
          .where((topic) => !_isBadMissionTopicTitle(topic.title))
          .toList(),
    );

    if (clean.length == 1 &&
        _isGenericMissionArchiveTopic(clean.single.title)) {
      return allowFallback
          ? _fallbackWeeklyTopicsForIssue(issue)
          : const <MissionQuarterlyTopic>[];
    }
    if (clean.isEmpty) {
      return allowFallback
          ? _fallbackWeeklyTopicsForIssue(issue)
          : const <MissionQuarterlyTopic>[];
    }
    return clean;
  }

  DateTime _sabbathDateForMissionWeek(int year, int quarter, int week) {
    final firstMonth = ((quarter - 1) * 3) + 1;
    final firstDay = DateTime(year, firstMonth, 1);
    final daysUntilSaturday =
        (DateTime.saturday - firstDay.weekday + DateTime.daysPerWeek) %
        DateTime.daysPerWeek;
    return firstDay.add(Duration(days: daysUntilSaturday + ((week - 1) * 7)));
  }

  String _formatMissionStoryDate(String raw) {
    final date = DateTime.tryParse(raw.trim());
    if (date == null) return raw.trim();
    return DateFormat('MMMM d, yyyy').format(date);
  }

  bool _looksLikeMissionDate(String text) {
    return RegExp(
      r'^(January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2},\s+\d{4}$',
      caseSensitive: false,
    ).hasMatch(text.trim());
  }

  List<MissionQuarterlyTopic> _parseTopicsFromExtractedText(String raw) {
    if (raw.trim().isEmpty) return const <MissionQuarterlyTopic>[];
    final lines = raw
        .split('\n')
        .map((e) => e.replaceAll('\u00a0', ' ').trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (lines.isEmpty) return const <MissionQuarterlyTopic>[];

    final dated = <MissionQuarterlyTopic>[];
    final plain = <MissionQuarterlyTopic>[];
    final seen = <String>{};

    void addTopic(
      List<MissionQuarterlyTopic> bucket, {
      required String title,
      required int page,
      String subtitle = '',
    }) {
      final cleanTitle = _cleanMissionTopicTitle(title);
      if (page <= 0 || cleanTitle.isEmpty) return;
      final lower = cleanTitle.toLowerCase();
      final isSectionHeader =
          RegExp(r'^[A-Z][A-Z\s\-\|]+$').hasMatch(cleanTitle) ||
          lower.contains('adventist mission') ||
          lower == 'contents' ||
          lower.contains('printable mission offering bank') ||
          lower.contains('mission offering bank') ||
          lower.contains('offering bank');
      if (isSectionHeader || _isBadMissionTopicTitle(cleanTitle)) return;

      final key = '$page|$lower';
      if (!seen.add(key)) return;
      bucket.add(
        MissionQuarterlyTopic(
          title: cleanTitle,
          page: page,
          subtitle: subtitle.trim(),
        ),
      );
    }

    for (final line in lines) {
      // Typical MQ line:
      // " 4 My Brand-New Life | January 3"
      final withDate = RegExp(
        r'^\s*(\d{1,3})\s+(.+?)\s+\|\s+(.+)$',
      ).firstMatch(line);
      if (withDate != null) {
        final page = int.tryParse(withDate.group(1) ?? '') ?? 0;
        final title = (withDate.group(2) ?? '').trim();
        final subtitle = (withDate.group(3) ?? '').trim();
        addTopic(dated, title: title, page: page, subtitle: subtitle);
        continue;
      }

      // Also include non-date content rows:
      // "30 Future Thirteenth Sabbath Projects"
      final plainMatch = RegExp(r'^\s*(\d{1,3})\s+(.+)$').firstMatch(line);
      if (plainMatch != null) {
        final page = int.tryParse(plainMatch.group(1) ?? '') ?? 0;
        final title = (plainMatch.group(2) ?? '').trim();
        addTopic(plain, title: title, page: page);
        continue;
      }

      // Some Adventist Mission PDFs extract TOC rows as:
      // "Happy Butterflies 4" or "Prayer of Faith .... 6".
      final trailingPage = RegExp(
        r'^\s*(.+?)\s*(?:\.{2,}|\s)\s(\d{1,3})\s*$',
      ).firstMatch(line);
      if (trailingPage != null) {
        final title = (trailingPage.group(1) ?? '').trim();
        final page = int.tryParse(trailingPage.group(2) ?? '') ?? 0;
        addTopic(plain, title: title, page: page);
      }
    }

    final out = dated.isNotEmpty ? dated : plain;
    return _orderedMissionTopics(out);
  }

  List<MissionQuarterlyTopic> _orderedMissionTopics(
    List<MissionQuarterlyTopic> input,
  ) {
    final byKey = <String, MissionQuarterlyTopic>{};
    for (final topic in input) {
      final cleanTitle = _cleanMissionTopicTitle(topic.title);
      if (cleanTitle.isEmpty || _isBadMissionTopicTitle(cleanTitle)) continue;
      final key = '${topic.page}|${cleanTitle.toLowerCase()}';
      byKey[key] = MissionQuarterlyTopic(
        title: cleanTitle,
        page: topic.page,
        subtitle: topic.subtitle,
      );
    }

    final ordered = byKey.values.toList()
      ..sort((a, b) {
        final byPage = a.page.compareTo(b.page);
        if (byPage != 0) return byPage;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return ordered;
  }

  String _cleanMissionTopicTitle(String raw) {
    return raw
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'\.{2,}'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^[\-\–—•]+\s*'), '')
        .trim();
  }

  bool _isBadMissionTopicTitle(String title) {
    final lower = title.trim().toLowerCase();
    if (lower.length < 4) return true;
    if (_isGenericMissionArchiveTopic(title)) return true;
    if (lower == 'contents') return true;
    if (lower.contains('view story list')) return true;
    if (lower.contains('download this issue')) return true;
    if (lower.contains('quarter') && lower.contains('mission')) return true;
    if (lower.contains('and then') && lower.contains('asked when')) return true;
    if (RegExp(r'^\d+$').hasMatch(lower)) return true;
    return false;
  }

  bool _isGenericMissionArchiveTopic(String title) {
    final lower = title.trim().toLowerCase();
    return lower.contains('previous adventist world mission stories') ||
        lower.contains('world mission stories & news') ||
        lower.contains('world mission stories and news');
  }

  (int, int)? _parseQuarterLabel(String raw) {
    final match = RegExp(
      r'(?:(1st|2nd|3rd|4th)\s+Quarter|([1-4])Q)\s+(\d{4})',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) return null;

    final ord = (match.group(1) ?? '').toLowerCase();
    final compactQuarter = int.tryParse(match.group(2) ?? '') ?? 0;
    final year = int.tryParse(match.group(3) ?? '') ?? 0;
    if (year <= 0) return null;

    int quarter = compactQuarter;
    if (ord.startsWith('1')) quarter = 1;
    if (ord.startsWith('2')) quarter = 2;
    if (ord.startsWith('3')) quarter = 3;
    if (ord.startsWith('4')) quarter = 4;
    if (quarter == 0) return null;

    return (year, quarter);
  }

  String _quarterTitle(int year, int quarter) {
    final ord = switch (quarter) {
      1 => '1st',
      2 => '2nd',
      3 => '3rd',
      _ => '4th',
    };
    return '$ord Quarter $year';
  }

  String _humanDate(int year, int quarter) {
    return switch (quarter) {
      1 => 'January · February · March $year',
      2 => 'April · May · June $year',
      3 => 'July · August · September $year',
      _ => 'October · November · December $year',
    };
  }

  String _toAbsoluteUrl(String href, String baseUrl) {
    final value = href.trim();
    if (value.isEmpty) return '';
    if (value.startsWith('http://') || value.startsWith('https://')) {
      return value;
    }
    final base = Uri.parse(baseUrl);
    return base.resolve(value).toString();
  }

  int _pageFromHref(String href) {
    if (href.isEmpty) return 0;
    final uri = Uri.tryParse(href);
    if (uri == null) return 0;

    final pageQuery = uri.queryParameters['page'];
    final pageFromQuery = int.tryParse(pageQuery ?? '');
    if (pageFromQuery != null && pageFromQuery > 0) return pageFromQuery;

    final fragment = uri.fragment;
    final pageFromFragment = int.tryParse(fragment.replaceFirst('page=', ''));
    if (pageFromFragment != null && pageFromFragment > 0) {
      return pageFromFragment;
    }

    final combined = '${uri.path} ${uri.fragment}'.toLowerCase();
    final fromPattern = RegExp(r'page[=/\-](\d{1,3})').firstMatch(combined);
    final page = int.tryParse(fromPattern?.group(1) ?? '');
    if (page != null && page > 0) return page;
    return 0;
  }

  bool _isMissionOfferingBankText(String text) {
    final lower = text.toLowerCase();
    return lower.contains('printable mission offering bank') ||
        (lower.contains('mission offering') && lower.contains('bank'));
  }

  bool _isMissionOfferingBankUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('offering-bank') ||
        lower.contains('offering_bank') ||
        lower.contains('printable-mission-offering-bank');
  }

  Future<Uint8List?> _extractLikelyCoverImage(Uint8List bytes) async {
    final candidates = <_ScoredImageCandidate>[
      ..._extractLikelyJpegCandidates(bytes),
      ..._extractLikelyPngCandidates(bytes),
    ]..sort((a, b) => a.startOffset.compareTo(b.startOffset));

    for (final candidate in candidates) {
      final normalized = await _normalizeCoverBytes(candidate.bytes);
      if (normalized != null && normalized.isNotEmpty) {
        return normalized;
      }
    }
    return null;
  }

  Future<File> _coverCacheFile(MissionQuarterlyIssue issue) async {
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/mission_covers');
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return File('${folder.path}/${_stableCacheKey(issue.effectivePdfUrl)}.png');
  }

  Future<Uint8List?> _readCachedCoverImage(MissionQuarterlyIssue issue) async {
    try {
      final file = await _coverCacheFile(issue);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCachedCoverImage(
    MissionQuarterlyIssue issue,
    Uint8List bytes,
  ) async {
    try {
      final file = await _coverCacheFile(issue);
      await file.writeAsBytes(bytes, flush: false);
    } catch (_) {
      // Cover caching should never block the library.
    }
  }

  String _stableCacheKey(String value) {
    const int fnvPrime = 0x01000193;
    int hash = 0x811C9DC5;
    for (final codeUnit in value.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * fnvPrime) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }

  List<_ScoredImageCandidate> _extractLikelyJpegCandidates(Uint8List bytes) {
    final candidates = <_ScoredImageCandidate>[];
    final len = bytes.length;
    int i = 0;
    while (i < len - 1) {
      if (bytes[i] == 0xFF && bytes[i + 1] == 0xD8) {
        final start = i;
        int end = -1;
        int j = i + 2;
        while (j < len - 1) {
          if (bytes[j] == 0xFF && bytes[j + 1] == 0xD9) {
            end = j + 1;
            break;
          }
          j++;
        }
        if (end > start) {
          final range = _ByteRange(start: start, end: end);
          if (range.length >= 5 * 1024) {
            final imageBytes = Uint8List.fromList(
              bytes.sublist(range.start, range.end + 1),
            );
            final meta = _readJpegMeta(imageBytes);
            if (meta != null &&
                meta.components > 1 &&
                meta.width >= 180 &&
                meta.height >= 180) {
              candidates.add(
                _ScoredImageCandidate(
                  bytes: imageBytes,
                  score: _scoreImageCandidate(
                    width: meta.width,
                    height: meta.height,
                    components: meta.components,
                    startOffset: start,
                  ),
                  startOffset: start,
                ),
              );
            }
          }
          i = end + 1;
          continue;
        }
      }
      i++;
    }

    if (candidates.isEmpty) return const <_ScoredImageCandidate>[];
    final early = candidates.where((c) => c.startOffset < 2200000).toList();
    final pool = early.isNotEmpty ? early : candidates;
    pool.sort((a, b) => a.startOffset.compareTo(b.startOffset));
    return pool;
  }

  List<_ScoredImageCandidate> _extractLikelyPngCandidates(Uint8List bytes) {
    const signature = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    const iendChunk = <int>[
      0x00,
      0x00,
      0x00,
      0x00,
      0x49,
      0x45,
      0x4E,
      0x44,
      0xAE,
      0x42,
      0x60,
      0x82,
    ];

    final starts = _findAllPattern(bytes, signature);
    if (starts.isEmpty) return const <_ScoredImageCandidate>[];

    final candidates = <_ScoredImageCandidate>[];
    for (final start in starts) {
      final endStart = _findPattern(
        bytes,
        iendChunk,
        from: start + signature.length,
      );
      if (endStart == -1) continue;
      final end = endStart + iendChunk.length - 1;
      final range = _ByteRange(start: start, end: end);
      if (range.length < 5 * 1024) continue;
      final imageBytes = Uint8List.fromList(
        bytes.sublist(range.start, range.end + 1),
      );
      final meta = _readPngMeta(imageBytes);
      if (meta == null) continue;
      if (meta.colorType == 0 || meta.colorType == 4) continue;
      if (meta.width < 180 || meta.height < 180) continue;

      candidates.add(
        _ScoredImageCandidate(
          bytes: imageBytes,
          score: _scoreImageCandidate(
            width: meta.width,
            height: meta.height,
            components: meta.channels,
            startOffset: start,
          ),
          startOffset: start,
        ),
      );
    }

    if (candidates.isEmpty) return const <_ScoredImageCandidate>[];
    final early = candidates.where((c) => c.startOffset < 2200000).toList();
    final pool = early.isNotEmpty ? early : candidates;
    pool.sort((a, b) => a.startOffset.compareTo(b.startOffset));
    return pool;
  }

  Future<bool> _isDecodableImage(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      frame.image.dispose();
      codec.dispose();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<Uint8List?> _normalizeCoverBytes(Uint8List bytes) async {
    if (await _isDecodableImage(bytes)) return bytes;

    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;

      final normalPng = Uint8List.fromList(img.encodePng(decoded, level: 1));
      if (!await _isDecodableImage(normalPng)) return null;

      // Some CMYK mission cover JPEGs decode as negative/inverted colors.
      // If the decoded image is unusually dark, try an inverted variant.
      final normalLuma = _averageLuminance(decoded);
      if (normalLuma < 100.0) {
        final inverted = img.invert(decoded.clone());
        final invertedPng = Uint8List.fromList(
          img.encodePng(inverted, level: 1),
        );
        if (await _isDecodableImage(invertedPng)) {
          final invertedLuma = _averageLuminance(inverted);
          if (invertedLuma > normalLuma + 18.0) {
            return invertedPng;
          }
        }
      }

      return normalPng;
    } catch (_) {}

    return null;
  }

  double _averageLuminance(img.Image image) {
    final width = image.width;
    final height = image.height;
    if (width == 0 || height == 0) return 0;

    final int stepX = width > 360 ? (width ~/ 360) : 1;
    final int stepY = height > 360 ? (height ~/ 360) : 1;

    double total = 0;
    int count = 0;

    for (int y = 0; y < height; y += stepY) {
      for (int x = 0; x < width; x += stepX) {
        final pixel = image.getPixel(x, y);
        final r = pixel.r.toDouble();
        final g = pixel.g.toDouble();
        final b = pixel.b.toDouble();
        total += 0.299 * r + 0.587 * g + 0.114 * b;
        count++;
      }
    }

    return count == 0 ? 0 : (total / count);
  }

  int _scoreImageCandidate({
    required int width,
    required int height,
    required int components,
    required int startOffset,
  }) {
    final area = width * height;
    final portraitBonus = height >= width ? 900000 : 0;
    final colorBonus = components >= 3 ? 600000 : 0;
    final earlyBonus = (2500000 - startOffset).clamp(0, 2500000);
    return area + portraitBonus + colorBonus + earlyBonus;
  }

  _JpegMeta? _readJpegMeta(Uint8List bytes) {
    if (bytes.length < 8) return null;
    if (bytes[0] != 0xFF || bytes[1] != 0xD8) return null;

    int i = 2;
    while (i + 3 < bytes.length) {
      if (bytes[i] != 0xFF) {
        i++;
        continue;
      }

      int marker = bytes[i + 1];
      i += 2;
      while (marker == 0xFF && i < bytes.length) {
        marker = bytes[i];
        i++;
      }

      if (marker == 0xD9 || marker == 0xDA) break;
      if (i + 1 >= bytes.length) break;

      final segLen = (bytes[i] << 8) | bytes[i + 1];
      if (segLen < 2) return null;
      final segmentStart = i + 2;
      final segmentEnd = i + segLen;
      if (segmentEnd > bytes.length) return null;

      final isSof =
          marker >= 0xC0 &&
          marker <= 0xCF &&
          marker != 0xC4 &&
          marker != 0xC8 &&
          marker != 0xCC;
      if (isSof && segmentStart + 5 < bytes.length) {
        final height = (bytes[segmentStart + 1] << 8) | bytes[segmentStart + 2];
        final width = (bytes[segmentStart + 3] << 8) | bytes[segmentStart + 4];
        final components = bytes[segmentStart + 5];
        if (width > 0 && height > 0 && components > 0) {
          return _JpegMeta(
            width: width,
            height: height,
            components: components,
          );
        }
      }

      i = segmentEnd;
    }
    return null;
  }

  _PngMeta? _readPngMeta(Uint8List bytes) {
    if (bytes.length < 33) return null;
    const signature = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
    for (int i = 0; i < signature.length; i++) {
      if (bytes[i] != signature[i]) return null;
    }

    final hasIhdr =
        bytes[12] == 0x49 &&
        bytes[13] == 0x48 &&
        bytes[14] == 0x44 &&
        bytes[15] == 0x52;
    if (!hasIhdr) return null;

    final width =
        (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
    final height =
        (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
    final colorType = bytes[25];
    if (width <= 0 || height <= 0) return null;

    final channels = switch (colorType) {
      0 => 1, // grayscale
      2 => 3, // RGB
      3 => 1, // indexed
      4 => 2, // grayscale + alpha
      6 => 4, // RGBA
      _ => 3,
    };

    return _PngMeta(
      width: width,
      height: height,
      colorType: colorType,
      channels: channels,
    );
  }

  List<int> _findAllPattern(Uint8List bytes, List<int> pattern) {
    final out = <int>[];
    int from = 0;
    while (from < bytes.length) {
      final idx = _findPattern(bytes, pattern, from: from);
      if (idx == -1) break;
      out.add(idx);
      from = idx + 1;
    }
    return out;
  }

  int _findPattern(Uint8List bytes, List<int> pattern, {int from = 0}) {
    if (pattern.isEmpty) return -1;
    final max = bytes.length - pattern.length;
    for (int i = from; i <= max; i++) {
      bool ok = true;
      for (int j = 0; j < pattern.length; j++) {
        if (bytes[i + j] != pattern[j]) {
          ok = false;
          break;
        }
      }
      if (ok) return i;
    }
    return -1;
  }
}

class _ByteRange {
  final int start;
  final int end;

  const _ByteRange({required this.start, required this.end});

  int get length => end - start + 1;
}

class _ScoredImageCandidate {
  final Uint8List bytes;
  final int score;
  final int startOffset;

  const _ScoredImageCandidate({
    required this.bytes,
    required this.score,
    required this.startOffset,
  });
}

class _JpegMeta {
  final int width;
  final int height;
  final int components;

  const _JpegMeta({
    required this.width,
    required this.height,
    required this.components,
  });
}

class _PngMeta {
  final int width;
  final int height;
  final int colorType;
  final int channels;

  const _PngMeta({
    required this.width,
    required this.height,
    required this.colorType,
    required this.channels,
  });
}
