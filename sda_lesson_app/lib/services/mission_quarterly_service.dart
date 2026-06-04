import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import '../models/mission_quarterly.dart';

class MissionQuarterlyService {
  static const String adultUrl = 'https://am.adventistmission.org/mq-adult';
  static const String childrenUrl =
      'https://am.adventistmission.org/mq-children';
  static const String _libraryCacheBox = 'mission_quarterly_cache';
  static const String _libraryCacheKey = 'mission_quarterly_library_v2';
  static const String _topicsCachePrefix = 'mission_quarterly_topics_';
  static const Map<String, String> _missionPageHeaders = {
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'Referer': 'https://am.adventistmission.org/',
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
  };
  static const Map<String, String> pdfRequestHeaders = {
    'Accept': 'application/pdf,*/*;q=0.8',
    'Accept-Language': 'en-US,en;q=0.9',
    'Referer': adultUrl,
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36',
  };

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  fetchLibrary({bool forceRefresh = false}) async {
    final cached = await _readCachedLibrary();

    if (!forceRefresh && _hasCachedLibrary(cached)) {
      unawaited(_refreshLibraryCache());
      return _sortLibrary(cached);
    }

    if (!forceRefresh) {
      final fallback = _fallbackLibrary();
      unawaited(_writeCachedLibrary(fallback));
      unawaited(_refreshLibraryCache());
      return fallback;
    }

    try {
      final fresh = await _fetchLibraryFromNetwork();
      return fresh;
    } catch (e) {
      debugPrint('MissionQuarterlyService library fetch failed: $e');
      if (_hasCachedLibrary(cached)) {
        return _sortLibrary(cached);
      }
      final fallback = _fallbackLibrary();
      unawaited(_writeCachedLibrary(fallback));
      return fallback;
    }
  }

  Future<void> _refreshLibraryCache() async {
    try {
      await _fetchLibraryFromNetwork();
    } catch (e) {
      debugPrint('Mission library background refresh skipped: $e');
    }
  }

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _fetchLibraryFromNetwork() async {
    final results = await Future.wait([
      _fetchIssuesForAudience(MissionQuarterlyAudience.adultYouth, adultUrl),
      _fetchIssuesForAudience(MissionQuarterlyAudience.children, childrenUrl),
    ]);
    final adult = results[0];
    final children = results[1];

    final fresh = _sortLibrary({
      MissionQuarterlyAudience.adultYouth: adult,
      MissionQuarterlyAudience.children: children,
    });
    await _writeCachedLibrary(fresh);
    return fresh;
  }

  static final Map<String, List<MissionQuarterlyTopic>> _tocCache = {};
  static final Map<String, Uint8List?> _coverImageCache = {};

  Future<Uint8List?> fetchIssueCoverImage(MissionQuarterlyIssue issue) async {
    if (_coverImageCache.containsKey(issue.pdfUrl)) {
      return _coverImageCache[issue.pdfUrl];
    }

    try {
      final cached = await _readCachedCoverImage(issue);
      if (cached != null && cached.isNotEmpty) {
        _coverImageCache[issue.pdfUrl] = cached;
        return cached;
      }

      final partialResponse = await http.get(
        Uri.parse(issue.pdfUrl),
        headers: const {...pdfRequestHeaders, 'Range': 'bytes=0-3200000'},
      );
      if ((partialResponse.statusCode == 200 ||
              partialResponse.statusCode == 206) &&
          partialResponse.bodyBytes.isNotEmpty) {
        final partialImage = await _extractLikelyCoverImage(
          partialResponse.bodyBytes,
        );
        if (partialImage != null && partialImage.isNotEmpty) {
          _coverImageCache[issue.pdfUrl] = partialImage;
          await _writeCachedCoverImage(issue, partialImage);
          return partialImage;
        }
      }

      final fullResponse = await http.get(
        Uri.parse(issue.pdfUrl),
        headers: pdfRequestHeaders,
      );
      if (fullResponse.statusCode != 200 || fullResponse.bodyBytes.isEmpty) {
        return null;
      }

      final image = await _extractLikelyCoverImage(fullResponse.bodyBytes);
      _coverImageCache[issue.pdfUrl] = image;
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
    if (_tocCache.containsKey(issue.pdfUrl)) {
      return _tocCache[issue.pdfUrl]!;
    }

    final cached = await _readCachedTopics(issue);
    if (cached.isNotEmpty) {
      _tocCache[issue.pdfUrl] = cached;
      unawaited(_refreshTopicCache(issue));
      return cached;
    }

    try {
      final fresh = await _fetchTopicsFromNetwork(issue);
      if (fresh.isNotEmpty) {
        _tocCache[issue.pdfUrl] = fresh;
        await _writeCachedTopics(issue, fresh);
      }
      return fresh;
    } catch (e) {
      debugPrint('Mission TOC parse failed: $e');
      return const <MissionQuarterlyTopic>[];
    }
  }

  Future<void> _refreshTopicCache(MissionQuarterlyIssue issue) async {
    try {
      final fresh = await _fetchTopicsFromNetwork(issue);
      if (fresh.isEmpty) return;
      _tocCache[issue.pdfUrl] = fresh;
      await _writeCachedTopics(issue, fresh);
    } catch (e) {
      debugPrint('Mission TOC background refresh skipped: $e');
    }
  }

  Future<List<MissionQuarterlyTopic>> _fetchTopicsFromNetwork(
    MissionQuarterlyIssue issue,
  ) async {
    try {
      final fromSource = await _fetchTopicsFromSourcePage(issue);
      if (fromSource.isNotEmpty) {
        return fromSource;
      }

      final response = await http.get(
        Uri.parse(issue.pdfUrl),
        headers: pdfRequestHeaders,
      );
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return const <MissionQuarterlyTopic>[];
      }

      final PdfDocument doc = PdfDocument(inputBytes: response.bodyBytes);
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

      final parsed = _parseTopicsFromExtractedText(scanText);
      return parsed;
    } catch (e) {
      debugPrint('Mission TOC parse failed: $e');
      return const <MissionQuarterlyTopic>[];
    }
  }

  Future<List<MissionQuarterlyIssue>> _fetchIssuesForAudience(
    MissionQuarterlyAudience audience,
    String landingUrl,
  ) async {
    try {
      final response = await http.get(
        Uri.parse(landingUrl),
        headers: _missionPageHeaders,
      );
      if (response.statusCode != 200) {
        throw Exception('Failed to load mission page (${response.statusCode})');
      }

      final body = utf8.decode(response.bodyBytes);
      final doc = html_parser.parse(body);
      final issues = <String, MissionQuarterlyIssue>{};

      final currentLabel = _extractFirstQuarterLabel(doc);
      final currentDownloadUrl = _extractCurrentDownloadUrl(doc, landingUrl);
      final landingCover = _extractCoverFromLanding(doc, landingUrl);

      if (currentLabel != null && currentDownloadUrl.isNotEmpty) {
        final parsed = _parseQuarterLabel(currentLabel);
        if (parsed != null) {
          final normalizedCurrentPdf = _preferPdfUrl(
            currentDownloadUrl,
            audience,
            parsed.$1,
            parsed.$2,
          );
          final key = '${parsed.$1}-Q${parsed.$2}';
          issues[key] = MissionQuarterlyIssue(
            audience: audience,
            title: _quarterTitle(parsed.$1, parsed.$2),
            year: parsed.$1,
            quarter: parsed.$2,
            humanDate: _humanDate(parsed.$1, parsed.$2),
            pdfUrl: normalizedCurrentPdf,
            sourceUrl: landingUrl,
            coverUrl: landingCover,
          );
        }
      }

      for (final anchor in doc.querySelectorAll('a[href]')) {
        final text = anchor.text.trim();
        final href = (anchor.attributes['href'] ?? '').trim();
        if (href.isEmpty) continue;
        if (_isMissionOfferingBankText(text) ||
            _isMissionOfferingBankUrl(href)) {
          continue;
        }

        final parsed = _parseQuarterLabel(text);
        if (parsed == null) continue;

        final year = parsed.$1;
        final quarter = parsed.$2;
        final key = '$year-Q$quarter';
        final absolute = _toAbsoluteUrl(href, landingUrl);

        issues[key] = MissionQuarterlyIssue(
          audience: audience,
          title: _quarterTitle(year, quarter),
          year: year,
          quarter: quarter,
          humanDate: _humanDate(year, quarter),
          pdfUrl: _preferPdfUrl(absolute, audience, year, quarter),
          sourceUrl: absolute,
          coverUrl: landingCover,
        );
      }

      const fromKey = (2025 * 10) + 1; // Q1 2025
      final now = DateTime.now();
      final currentQuarter = ((now.month - 1) ~/ 3) + 1;
      final toKey = (now.year * 10) + currentQuarter;

      final out =
          issues.values
              .where((i) => i.sortKey >= fromKey && i.sortKey <= toKey)
              .toList()
            ..sort((a, b) => b.sortKey.compareTo(a.sortKey));

      // Fill any missing quarter with a predictable PDF URL pattern.
      final withFallbacks = _fillMissingQuarters(audience, out, landingCover);
      withFallbacks.sort((a, b) => b.sortKey.compareTo(a.sortKey));
      return withFallbacks;
    } catch (e) {
      debugPrint('MissionQuarterlyService error ($landingUrl): $e');
      return _fallbackIssuesForAudience(audience);
    }
  }

  List<MissionQuarterlyIssue> _fallbackIssuesForAudience(
    MissionQuarterlyAudience audience,
  ) {
    final issues = _fillMissingQuarters(audience, const [], '');
    issues.sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return issues;
  }

  Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>
  _fallbackLibrary() {
    return _sortLibrary({
      MissionQuarterlyAudience.adultYouth: _fallbackIssuesForAudience(
        MissionQuarterlyAudience.adultYouth,
      ),
      MissionQuarterlyAudience.children: _fallbackIssuesForAudience(
        MissionQuarterlyAudience.children,
      ),
    });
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

  Future<Map<MissionQuarterlyAudience, List<MissionQuarterlyIssue>>>
  _readCachedLibrary() async {
    try {
      final box = await Hive.openBox(_libraryCacheBox);
      final raw = box.get(_libraryCacheKey);
      if (raw == null) return const {};

      final decoded = raw is String ? jsonDecode(raw) : raw;
      if (decoded is! Map) return const {};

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

      return _sortLibrary({
        MissionQuarterlyAudience.adultYouth: parseList(
          MissionQuarterlyAudience.adultYouth,
          decoded['adultYouth'],
        ),
        MissionQuarterlyAudience.children: parseList(
          MissionQuarterlyAudience.children,
          decoded['children'],
        ),
      });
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
      'title': issue.title,
      'year': issue.year,
      'quarter': issue.quarter,
      'humanDate': issue.humanDate,
      'pdfUrl': issue.pdfUrl,
      'sourceUrl': issue.sourceUrl,
      'coverUrl': issue.coverUrl,
    };
  }

  MissionQuarterlyIssue? _issueFromJson(
    MissionQuarterlyAudience audience,
    Map<dynamic, dynamic> raw,
  ) {
    final year = int.tryParse((raw['year'] ?? '').toString()) ?? 0;
    final quarter = int.tryParse((raw['quarter'] ?? '').toString()) ?? 0;
    final pdfUrl = (raw['pdfUrl'] ?? '').toString();
    if (year <= 0 || quarter <= 0 || pdfUrl.trim().isEmpty) return null;
    return MissionQuarterlyIssue(
      audience: audience,
      title: (raw['title'] ?? _quarterTitle(year, quarter)).toString(),
      year: year,
      quarter: quarter,
      humanDate: (raw['humanDate'] ?? _humanDate(year, quarter)).toString(),
      pdfUrl: pdfUrl,
      sourceUrl: (raw['sourceUrl'] ?? pdfUrl).toString(),
      coverUrl: (raw['coverUrl'] ?? '').toString(),
    );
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
    return '$_topicsCachePrefix${_cacheSafe(issue.pdfUrl)}';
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
      final response = await http.get(
        Uri.parse(sourceUrl),
        headers: _missionPageHeaders,
      );
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        return const <MissionQuarterlyTopic>[];
      }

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
    } catch (e) {
      debugPrint('Mission source TOC parse failed ($sourceUrl): $e');
      return const <MissionQuarterlyTopic>[];
    }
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

  bool _looksLikeMissionDate(String text) {
    return RegExp(
      r'^(January|February|March|April|May|June|July|August|September|October|November|December)\s+\d{1,2},\s+\d{4}$',
      caseSensitive: false,
    ).hasMatch(text.trim());
  }

  List<MissionQuarterlyIssue> _fillMissingQuarters(
    MissionQuarterlyAudience audience,
    List<MissionQuarterlyIssue> existing,
    String coverUrl,
  ) {
    final byKey = <String, MissionQuarterlyIssue>{
      for (final issue in existing) '${issue.year}-Q${issue.quarter}': issue,
    };

    final now = DateTime.now();
    final currentQuarter = ((now.month - 1) ~/ 3) + 1;
    for (int year = 2025; year <= now.year; year++) {
      final maxQuarter = year == now.year ? currentQuarter : 4;
      for (int quarter = 1; quarter <= maxQuarter; quarter++) {
        final key = '$year-Q$quarter';
        if (byKey.containsKey(key)) continue;
        final pdfUrl = _syntheticPdfUrl(audience, year, quarter);
        byKey[key] = MissionQuarterlyIssue(
          audience: audience,
          title: _quarterTitle(year, quarter),
          year: year,
          quarter: quarter,
          humanDate: _humanDate(year, quarter),
          pdfUrl: pdfUrl,
          sourceUrl: pdfUrl,
          coverUrl: coverUrl,
        );
      }
    }

    return byKey.values.toList();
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
    if (lower == 'contents') return true;
    if (lower.contains('view story list')) return true;
    if (lower.contains('download this issue')) return true;
    if (lower.contains('quarter') && lower.contains('mission')) return true;
    if (lower.contains('and then') && lower.contains('asked when')) return true;
    if (RegExp(r'^\d+$').hasMatch(lower)) return true;
    return false;
  }

  String? _extractFirstQuarterLabel(dom.Document doc) {
    final quarterPattern = RegExp(r'(1st|2nd|3rd|4th)\s+Quarter\s+\d{4}');
    for (final node in doc.querySelectorAll('h1, h2, h3, h4, p, strong, a')) {
      final text = node.text.trim();
      if (quarterPattern.hasMatch(text)) {
        return quarterPattern.firstMatch(text)?.group(0);
      }
    }
    return null;
  }

  String _extractCurrentDownloadUrl(dom.Document doc, String landingUrl) {
    for (final anchor in doc.querySelectorAll('a[href]')) {
      final text = anchor.text.toLowerCase().trim();
      final href = (anchor.attributes['href'] ?? '').trim();
      if (href.isEmpty) continue;
      if (_isMissionOfferingBankText(text) || _isMissionOfferingBankUrl(href)) {
        continue;
      }
      if (text.contains('download this issue')) {
        return _toAbsoluteUrl(href, landingUrl);
      }
    }

    for (final anchor in doc.querySelectorAll('a[href]')) {
      final href = (anchor.attributes['href'] ?? '').trim();
      if (href.isEmpty) continue;
      if (_isMissionOfferingBankUrl(href)) continue;
      if (href.toLowerCase().endsWith('.pdf')) {
        return _toAbsoluteUrl(href, landingUrl);
      }
    }
    return '';
  }

  String _extractCoverFromLanding(dom.Document doc, String landingUrl) {
    for (final img in doc.querySelectorAll('img[src]')) {
      final src = (img.attributes['src'] ?? '').trim();
      if (src.isEmpty) continue;
      final lower = src.toLowerCase();
      if (lower.contains('mqadult') ||
          lower.contains('mqchildren') ||
          lower.contains('quarter') ||
          lower.contains('cover')) {
        return _toAbsoluteUrl(src, landingUrl);
      }
    }
    return '';
  }

  (int, int)? _parseQuarterLabel(String raw) {
    final match = RegExp(
      r'(1st|2nd|3rd|4th)\s+Quarter\s+(\d{4})',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) return null;

    final ord = (match.group(1) ?? '').toLowerCase();
    final year = int.tryParse(match.group(2) ?? '') ?? 0;
    if (year <= 0) return null;

    int quarter = 0;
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

  String _preferPdfUrl(
    String absoluteUrl,
    MissionQuarterlyAudience audience,
    int year,
    int quarter,
  ) {
    final raw = absoluteUrl.trim();
    if (raw.isEmpty) return _syntheticPdfUrl(audience, year, quarter);

    final uri = Uri.tryParse(raw);
    final lowerPath = (uri?.path ?? raw.split('?').first).toLowerCase();
    final expectedPrefix = audience == MissionQuarterlyAudience.adultYouth
        ? 'mqa'
        : 'mqc';
    final yy = (year % 100).toString().padLeft(2, '0');
    final expectedFile = '$expectedPrefix${yy}q$quarter.pdf';

    if (lowerPath.endsWith(expectedFile)) return raw;
    return _syntheticPdfUrl(audience, year, quarter);
  }

  String _syntheticPdfUrl(
    MissionQuarterlyAudience audience,
    int year,
    int quarter,
  ) {
    final yy = (year % 100).toString().padLeft(2, '0');
    final prefix = audience == MissionQuarterlyAudience.adultYouth
        ? 'mqa'
        : 'mqc';
    return 'https://am.adventistmission.org/$prefix${yy}q$quarter.pdf';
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
    return File('${folder.path}/${_stableCacheKey(issue.pdfUrl)}.png');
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
