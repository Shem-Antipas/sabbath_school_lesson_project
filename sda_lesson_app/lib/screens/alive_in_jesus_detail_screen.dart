import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:intl/intl.dart';
import '../providers/data_providers.dart';
import 'alive_in_jesus_reader_screen.dart';
import '../models/lesson.dart';
import '../services/pdf_lesson_cache_service.dart';
import '../utils/search_highlight_helper.dart';
import '../widgets/skeleton_loader.dart';

class AliveInJesusDetailScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic> guideData;

  const AliveInJesusDetailScreen({super.key, required this.guideData});

  @override
  ConsumerState<AliveInJesusDetailScreen> createState() =>
      _AliveInJesusDetailScreenState();
}

class _AliveInJesusDetailScreenState
    extends ConsumerState<AliveInJesusDetailScreen> {
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final String rawId = widget.guideData['id'].toString();
    final String cleanId = rawId.startsWith('en/') ? rawId.substring(3) : rawId;
    final String normalizedId =
        rawId.startsWith('en/') || rawId.startsWith('sw/')
        ? rawId
        : "en/$rawId";
    final tocQuarterlyId = _resolveTocQuarterlyId(normalizedId);

    final title = widget.guideData['title'] ?? 'Study Guide';
    final cover = _sanitizeImageUrl(
      (widget.guideData['fullCoverUrl'] ?? widget.guideData['cover'] ?? '')
          .toString(),
      rawId,
    );

    final asyncData = ref.watch(aliveInJesusDetailsProvider(cleanId));
    final asyncTocLessons = ref.watch(lessonsProvider(tocQuarterlyId));
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final primaryColor = colorScheme.primary;
    final onPrimary = colorScheme.onPrimary;
    final isDark = theme.brightness == Brightness.dark;
    final appBarBrightness = ThemeData.estimateBrightnessForColor(primaryColor);
    final searchFillColor = appBarBrightness == Brightness.dark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        title: _isSearching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                style: TextStyle(color: onPrimary),
                decoration: InputDecoration(
                  hintText: "Search lessons...",
                  hintStyle: TextStyle(
                    color: onPrimary.withValues(alpha: 0.75),
                  ),
                  filled: true,
                  fillColor: searchFillColor,
                  border: InputBorder.none,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                onChanged: (value) =>
                    setState(() => _searchQuery = value.toLowerCase()),
              )
            : Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
        backgroundColor: primaryColor,
        foregroundColor: onPrimary,
        elevation: 0,
        actions: [
          IconButton(
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() {
                if (_isSearching) {
                  _isSearching = false;
                  _searchQuery = '';
                  _searchController.clear();
                } else {
                  _isSearching = true;
                }
              });
            },
          ),
        ],
      ),
      body: asyncData.when(
        loading: () => const AppSkeletonLoader(
          layout: SkeletonLayout.reader,
          itemCount: 8,
        ),
        error: (err, stack) => _buildFromTocOrFallback(
          context: context,
          asyncTocLessons: asyncTocLessons,
          cleanId: cleanId,
          normalizedQuarterlyId: normalizedId,
          title: title,
          cover: cover,
          description: (widget.guideData['description'] ?? '').toString(),
          primaryColor: primaryColor,
          isDark: isDark,
          details: null,
        ),
        data: (details) {
          final quarterly = _asMap(details?['quarterly']) ?? widget.guideData;
          final description =
              (quarterly['description'] ??
                      widget.guideData['description'] ??
                      '')
                  .toString();

          return _buildFromTocOrFallback(
            context: context,
            asyncTocLessons: asyncTocLessons,
            cleanId: cleanId,
            normalizedQuarterlyId: normalizedId,
            title: title,
            cover: cover,
            description: description,
            primaryColor: primaryColor,
            isDark: isDark,
            details: details,
          );
        },
      ),
    );
  }

  Widget _buildFromTocOrFallback({
    required BuildContext context,
    required AsyncValue<List<Lesson>> asyncTocLessons,
    required String cleanId,
    required String normalizedQuarterlyId,
    required String title,
    required String cover,
    required String description,
    required Color primaryColor,
    required bool isDark,
    required Map<String, dynamic>? details,
  }) {
    final babiesContext = _isBabiesGuideContext();
    final detailsLessonsRaw = _extractRawLessons(details);
    final filteredRawLessons = _filterRawLessons(detailsLessonsRaw);

    if (filteredRawLessons.isNotEmpty) {
      return CustomScrollView(
        slivers: [
          _buildAboutHeader(cover, description, isDark),
          _buildForcedVerticalList(
            context,
            filteredRawLessons,
            cleanId,
            primaryColor,
            babiesContext: babiesContext,
          ),
        ],
      );
    }

    final pdfResources = _filterPdfResources(
      _extractPdfResources(
        details,
        title,
        normalizedQuarterlyId,
        babiesContext: babiesContext,
      ),
    );
    if (pdfResources.isNotEmpty) {
      return CustomScrollView(
        slivers: [
          _buildAboutHeader(cover, description, isDark),
          _buildPdfResourceList(context, pdfResources, normalizedQuarterlyId),
        ],
      );
    }

    return asyncTocLessons.when(
      loading: () =>
          const AppSkeletonLoader(layout: SkeletonLayout.list, itemCount: 6),
      error: (_, __) => _searchQuery.isNotEmpty
          ? _buildNoSearchResults()
          : _buildSingleResourceFallback(context, primaryColor, title, cover),
      data: (tocLessons) {
        final filteredTocLessons = _filterModelLessons(tocLessons);
        if (filteredTocLessons.isEmpty) {
          if (_searchQuery.isNotEmpty) {
            return _buildNoSearchResults();
          }
          return _buildSingleResourceFallback(
            context,
            primaryColor,
            title,
            cover,
          );
        }

        return CustomScrollView(
          slivers: [
            _buildAboutHeader(cover, description, isDark),
            _buildForcedVerticalListFromLessonModels(
              context,
              filteredTocLessons,
              cleanId,
              babiesContext: babiesContext,
            ),
          ],
        );
      },
    );
  }

  Map<String, dynamic>? _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }

  List<dynamic> _extractRawLessons(Map<String, dynamic>? details) {
    if (details == null) return const <dynamic>[];

    final out = <Map<String, dynamic>>[];
    final seen = <String>{};
    final quarterly = _asMap(details['quarterly']);

    void addNode(Map<String, dynamic> node) {
      final normalized = _normalizeRawLessonNode(node);
      if (normalized == null) return;

      final normalizedId = _normalizeQuarterlyId(
        normalized['id'].toString(),
      ).toLowerCase();
      final normalizedTitle = normalized['title'].toString().trim().toLowerCase();
      final normalizedDate =
          normalized['start_date'].toString().trim().toLowerCase();
      final dedupeKey =
          '$normalizedId|$normalizedTitle|$normalizedDate';
      if (seen.contains(dedupeKey)) return;
      seen.add(dedupeKey);
      out.add(normalized);
    }

    void absorbList(dynamic source) {
      if (source is! List) return;
      for (final item in source) {
        if (item is! Map) continue;
        addNode(Map<String, dynamic>.from(item));
      }
    }

    final listCandidates = <dynamic>[
      details['lessons'],
      details['toc'],
      details['children'],
      details['items'],
      details['sections'],
      details['resources'],
      details['results'],
      details['rows'],
      quarterly?['lessons'],
      quarterly?['toc'],
      quarterly?['children'],
      quarterly?['items'],
      quarterly?['sections'],
      quarterly?['resources'],
      quarterly?['results'],
      quarterly?['rows'],
    ];

    for (final candidate in listCandidates) {
      absorbList(candidate);
    }

    if (out.isNotEmpty) return out;

    for (final node in _collectMapNodes(details)) {
      addNode(node);
    }

    return out;
  }

  Map<String, dynamic>? _normalizeRawLessonNode(Map<String, dynamic> node) {
    final title = (node['title'] ?? node['name'] ?? node['label'] ?? '')
        .toString()
        .trim();
    final pathOrUrl =
        (node['path'] ??
                node['url'] ??
                node['href'] ??
                node['link'] ??
                node['target'] ??
                '')
            .toString();
    final rawId = (node['id'] ?? node['index'] ?? '').toString().trim();

    if (title.isEmpty && rawId.isEmpty && pathOrUrl.trim().isEmpty) {
      return null;
    }

    final extractedFromPath = _extractQuarterlyCandidate(pathOrUrl) ?? '';
    final id = rawId.isNotEmpty ? rawId : extractedFromPath;
    final hasIndex = (node['index'] ?? '').toString().trim().isNotEmpty;
    final hasNavigation =
        id.isNotEmpty || pathOrUrl.trim().isNotEmpty || hasIndex;
    if ((title.isEmpty && id.isEmpty) || !hasNavigation) return null;

    final currentQuarterlyId = _normalizeQuarterlyId(
      widget.guideData['id'].toString(),
    ).toLowerCase();
    final candidateQuarterlyId = _normalizeQuarterlyId(id).toLowerCase();
    if (candidateQuarterlyId == currentQuarterlyId &&
        pathOrUrl.trim().isEmpty &&
        !hasIndex) {
      // Ignore self-referential root nodes so TOC sources can take precedence.
      return null;
    }

    final date =
        (node['start_date'] ?? node['date'] ?? node['human_date'] ?? '')
            .toString()
            .trim();
    final cover = (node['cover'] ?? node['image'] ?? '').toString().trim();
    final subtitle = (node['subtitle'] ?? node['description'] ?? '')
        .toString()
        .trim();
    final group = (node['group'] ?? widget.guideData['group'] ?? '')
        .toString()
        .trim();

    return {
      'id': id,
      'index': (node['index'] ?? '').toString(),
      'title': title.isNotEmpty ? title : 'Lesson',
      'start_date': date,
      'date': date,
      'cover': cover,
      'description': subtitle,
      'group': group,
      'path': pathOrUrl,
    };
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

  List<dynamic> _filterRawLessons(List<dynamic> lessons) {
    if (_searchQuery.isEmpty) return lessons;
    return lessons.where((lesson) {
      final title = (lesson['title'] ?? '').toString();
      return SearchHighlightHelper.countMatches(title, _searchQuery) > 0;
    }).toList();
  }

  List<Lesson> _filterModelLessons(List<Lesson> lessons) {
    if (_searchQuery.isEmpty) return lessons;
    return lessons
        .where(
          (lesson) =>
              SearchHighlightHelper.countMatches(lesson.title, _searchQuery) >
              0,
        )
        .toList();
  }

  List<_PdfResource> _filterPdfResources(List<_PdfResource> resources) {
    if (_searchQuery.isEmpty) return resources;
    return resources
        .where(
          (r) => SearchHighlightHelper.countMatches(r.title, _searchQuery) > 0,
        )
        .toList();
  }

  List<_PdfResource> _extractPdfResources(
    Map<String, dynamic>? details,
    String fallbackTitle,
    String quarterlyId, {
    required bool babiesContext,
  }) {
    if (details == null) return const <_PdfResource>[];

    final out = <_PdfResource>[];
    final seen = <String>{};

    void add(String? url, String? title, String? date) {
      final normalizedUrl = (url ?? '').trim();
      if (!normalizedUrl.startsWith('http')) return;
      if (seen.contains(normalizedUrl)) return;
      seen.add(normalizedUrl);
      final resolvedTitle = (title == null || title.trim().isEmpty)
          ? fallbackTitle
          : title.trim();
      out.add(
        _PdfResource(
          title: resolvedTitle,
          url: normalizedUrl,
          date: _resolveDisplayDate(
            resolvedTitle,
            (date ?? '').toString().trim(),
            quarterlyId,
            babiesContext: babiesContext,
          ),
        ),
      );
    }

    final quarterly = _asMap(details['quarterly']);

    add(
      details['pdf']?.toString(),
      details['title']?.toString(),
      details['date']?.toString(),
    );
    add(
      quarterly?['pdf']?.toString(),
      quarterly?['title']?.toString() ?? details['title']?.toString(),
      quarterly?['human_date']?.toString() ?? details['date']?.toString(),
    );

    final listCandidates = <dynamic>[
      details['pdfs'],
      quarterly?['pdfs'],
      details['resources'],
      quarterly?['resources'],
    ];

    for (final candidate in listCandidates) {
      if (candidate is! List) continue;
      for (final entry in candidate) {
        if (entry is! Map) continue;
        final node = Map<String, dynamic>.from(entry);
        add(
          (node['src'] ?? node['url'] ?? node['target']).toString(),
          (node['title'] ?? node['name'] ?? node['label'] ?? fallbackTitle)
              .toString(),
          (node['human_date'] ?? node['date'] ?? '').toString(),
        );
      }
    }

    return out;
  }

  bool _looksLikeQuarterlyResourceId(String rawId) {
    return _extractQuarterlyCandidate(rawId) != null;
  }

  String? _extractQuarterlyCandidate(String rawId) {
    final input = rawId.trim().toLowerCase();
    if (input.isEmpty) return null;

    final quarterPattern = RegExp(r'^\d{4}-\d{2}-[a-z0-9-]+$');
    if (quarterPattern.hasMatch(input)) return input;

    final directLangPattern = RegExp(r'^[a-z]{2}/(\d{4}-\d{2}-[a-z0-9-]+)$');
    final directLangMatch = directLangPattern.firstMatch(input);
    if (directLangMatch != null) return directLangMatch.group(1);

    final parts = input.split('/').where((p) => p.trim().isNotEmpty).toList();
    for (int i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (!quarterPattern.hasMatch(part)) continue;

      final isLast = i == parts.length - 1;
      if (isLast) return part;

      final next = parts[i + 1];
      final nextLooksLikeLessonIndex =
          RegExp(r'^\d{1,2}$').hasMatch(next) ||
          RegExp(r'^[a-z0-9]{1,3}$').hasMatch(next);
      if (nextLooksLikeLessonIndex) return null;
      return part;
    }

    return null;
  }

  String _normalizeQuarterlyId(String rawId) {
    final candidate = _extractQuarterlyCandidate(rawId);
    if (candidate == null) {
      final clean = rawId.trim();
      if (clean.startsWith('en/') || clean.startsWith('sw/')) return clean;
      return 'en/$clean';
    }
    if (rawId.trim().startsWith('sw/')) return 'sw/$candidate';
    return 'en/$candidate';
  }

  String _normalizeLessonPath(String cleanQuarterlyId, String lessonId) {
    String normalizedLessonId = lessonId.trim();
    if (!normalizedLessonId.startsWith('en/') &&
        !normalizedLessonId.startsWith('sw/') &&
        normalizedLessonId.contains('/')) {
      normalizedLessonId = normalizedLessonId.split('/').last;
    }
    if (normalizedLessonId.startsWith('en/') ||
        normalizedLessonId.startsWith('sw/')) {
      return normalizedLessonId;
    }
    return 'en/$cleanQuarterlyId/$normalizedLessonId';
  }

  String _resolveTocQuarterlyId(String normalizedIdRaw) {
    final normalized = normalizedIdRaw.trim();
    return normalized.startsWith('en/') || normalized.startsWith('sw/')
        ? normalized
        : 'en/$normalized';
  }

  void _openNestedQuarterly(
    BuildContext context, {
    required String quarterlyIdRaw,
    required String title,
    String? cover,
    String? description,
    String? group,
    String? humanDate,
  }) {
    final quarterlyId = _normalizeQuarterlyId(quarterlyIdRaw);
    final current = _normalizeQuarterlyId(widget.guideData['id'].toString());
    if (quarterlyId.toLowerCase() == current.toLowerCase()) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              AliveInJesusReaderScreen(lessonId: quarterlyId, title: title),
        ),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AliveInJesusDetailScreen(
          guideData: {
            'id': quarterlyId,
            'title': title,
            'cover':
                cover ??
                widget.guideData['cover'] ??
                widget.guideData['fullCoverUrl'] ??
                '',
            'fullCoverUrl':
                cover ??
                widget.guideData['fullCoverUrl'] ??
                widget.guideData['cover'] ??
                '',
            'description': description ?? '',
            'group': group ?? widget.guideData['group'] ?? '',
            'human_date': humanDate ?? '',
          },
        ),
      ),
    );
  }

  Widget _buildAboutHeader(String url, String desc, bool isDark) {
    final colorScheme = Theme.of(context).colorScheme;
    final safeUrl = _looksLikeImageUrl(url) ? url : '';
    return SliverToBoxAdapter(
      child: Container(
        color: Colors.transparent,
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: safeUrl.isNotEmpty
                  ? CachedNetworkImage(
                      imageUrl: safeUrl,
                      width: 100,
                      height: 140,
                      fit: BoxFit.cover,
                      errorWidget: (c, u, e) => Container(
                        color: colorScheme.surfaceContainerHighest,
                        width: 100,
                        height: 140,
                        child: Icon(
                          Icons.book,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Container(
                      color: colorScheme.surfaceContainerHighest,
                      width: 100,
                      height: 140,
                      child: Icon(
                        Icons.book,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    "ABOUT THIS GUIDE",
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: colorScheme.onSurfaceVariant,
                      letterSpacing: 1.0,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    desc.isEmpty ? "No description available." : desc,
                    maxLines: 8,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: isDark
                          ? colorScheme.onSurface.withValues(alpha: 0.85)
                          : colorScheme.onSurface,
                      height: 1.4,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildForcedVerticalList(
    BuildContext context,
    List lessons,
    String cleanId,
    Color primaryColor, {
    required bool babiesContext,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final lesson = lessons[index];
        final lessonTitle = lesson['title'] ?? 'Lesson ${index + 1}';
        final rawDate = (lesson['start_date'] ?? lesson['date'] ?? '')
            .toString();
        final endDate = (lesson['end_date'] ?? '').toString();
        
        final date = _formatDateRangeFromMap(
          cleanId,
          rawDate,
          endDate,
          lessonTitle.toString(),
          babiesContext: babiesContext,
        );

        return Column(
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 8,
              ),
              // Grey numbered avatar
              leading: CircleAvatar(
                backgroundColor: isDark ? Colors.white10 : Colors.grey[200],
                child: Text(
                  "${index + 1}",
                  style: TextStyle(
                    color: isDark ? Colors.white : Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              title: Text(
                lessonTitle,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              // Date subtitle
              subtitle: date.isNotEmpty
                  ? Text(
                      date,
                      style: TextStyle(
                        color: isDark ? Colors.grey[400] : Colors.grey,
                      ),
                    )
                  : null,
              trailing: Icon(
                Icons.chevron_right,
                size: 20,
                color: isDark ? Colors.grey[400] : Colors.grey,
              ),
              onTap: () {
                final rawLessonId = (lesson['id'] ?? lesson['index'] ?? '')
                    .toString();

                if (_looksLikeQuarterlyResourceId(rawLessonId)) {
                  _openNestedQuarterly(
                    context,
                    quarterlyIdRaw: rawLessonId,
                    title: lessonTitle.toString(),
                    cover: (lesson['cover'] ?? lesson['image'] ?? '')
                        .toString(),
                    description:
                        (lesson['description'] ?? lesson['subtitle'] ?? '')
                            .toString(),
                    group: (lesson['group'] ?? widget.guideData['group'] ?? '')
                        .toString(),
                    humanDate: date.toString(),
                  );
                  return;
                }

                final lessonIdPart = rawLessonId.isNotEmpty
                    ? rawLessonId
                    : (index + 1).toString().padLeft(2, '0');
                final finalLessonId = _normalizeLessonPath(
                  cleanId,
                  lessonIdPart,
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AliveInJesusReaderScreen(
                      lessonId: finalLessonId,
                      title: lessonTitle.toString(),
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 1, indent: 70),
          ],
        );
      }, childCount: lessons.length),
    );
  }

  Widget _buildForcedVerticalListFromLessonModels(
    BuildContext context,
    List<Lesson> lessons,
    String cleanId, {
    required bool babiesContext,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final lesson = lessons[index];
        final date = _formatLessonDateDisplay(
          lesson,
          cleanId,
          babiesContext: babiesContext,
        );

        return Column(
          children: [
            ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 8,
              ),
              leading: CircleAvatar(
                backgroundColor: isDark ? Colors.white10 : Colors.grey[200],
                child: Text(
                  "${index + 1}",
                  style: TextStyle(
                    color: isDark ? Colors.white : Colors.black,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              title: Text(
                lesson.title.isNotEmpty ? lesson.title : 'Lesson ${index + 1}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              subtitle: date.isNotEmpty
                  ? Text(
                      date,
                      style: TextStyle(
                        color: isDark ? Colors.grey[400] : Colors.grey,
                      ),
                    )
                  : null,
              trailing: Icon(
                Icons.chevron_right,
                size: 20,
                color: isDark ? Colors.grey[400] : Colors.grey,
              ),
              onTap: () {
                if (_looksLikeQuarterlyResourceId(lesson.id)) {
                  _openNestedQuarterly(
                    context,
                    quarterlyIdRaw: lesson.id,
                    title: lesson.title.isNotEmpty
                        ? lesson.title
                        : 'Lesson ${index + 1}',
                    cover: lesson.cover,
                    description: lesson.subtitle,
                    humanDate: lesson.startDate,
                  );
                  return;
                }

                final lessonIdPart = lesson.id.isNotEmpty
                    ? lesson.id
                    : (index + 1).toString().padLeft(2, '0');
                final finalLessonId = _normalizeLessonPath(
                  cleanId,
                  lessonIdPart,
                );
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AliveInJesusReaderScreen(
                      lessonId: finalLessonId,
                      title: lesson.title.isNotEmpty
                          ? lesson.title
                          : 'Lesson ${index + 1}',
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 1, indent: 70),
          ],
        );
      }, childCount: lessons.length),
    );
  }

  Widget _buildSingleResourceFallback(
    BuildContext context,
    Color color,
    String title,
    String cover,
  ) {
    final rawId = widget.guideData['id']?.toString() ?? '';
    final normalizedId = rawId.startsWith('en/') || rawId.startsWith('sw/')
        ? rawId
        : 'en/$rawId';
    final parentQuarterlyId = _parentQuarterlyIdFromAijLeaf(normalizedId);
    final openResourceId = parentQuarterlyId ?? normalizedId;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (cover.toString().isNotEmpty)
            CachedNetworkImage(
              imageUrl: cover,
              height: 200,
              errorWidget: (context, url, error) => Container(
                width: 180,
                height: 200,
                alignment: Alignment.center,
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                child: Icon(
                  Icons.image_not_supported,
                  size: 42,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 20),
          Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
            ),
            onPressed: () {
              if (parentQuarterlyId != null) {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => AliveInJesusDetailScreen(
                      guideData: {
                        'id': parentQuarterlyId,
                        'title': _containerTitleFromQuarterlyId(
                          parentQuarterlyId,
                          title,
                        ),
                        'cover': cover,
                        'fullCoverUrl': cover,
                        'description': (widget.guideData['description'] ?? '')
                            .toString(),
                        'group': (widget.guideData['group'] ?? '').toString(),
                        'human_date': (widget.guideData['human_date'] ?? '')
                            .toString(),
                      },
                    ),
                  ),
                );
                return;
              }

              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => AliveInJesusReaderScreen(
                    lessonId: openResourceId,
                    title: title,
                  ),
                ),
              );
            },
            child: Text(
              "OPEN RESOURCE",
              style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPdfResourceList(
    BuildContext context,
    List<_PdfResource> items,
    String normalizedQuarterlyId,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SliverList(
      delegate: SliverChildBuilderDelegate((context, index) {
        final item = items[index];

        return _PdfResourceTile(
          item: item,
          index: index,
          normalizedQuarterlyId: normalizedQuarterlyId,
          isDark: isDark,
        );
      }, childCount: items.length),
    );
  }

  Widget _buildNoSearchResults() {
    return const Center(
      child: Text(
        "No lessons found for your search.",
        style: TextStyle(fontSize: 16),
      ),
    );
  }

  bool _isBabiesGuideContext() {
    final id = (widget.guideData['id'] ?? '').toString().toLowerCase();
    final title = (widget.guideData['title'] ?? '').toString().toLowerCase();
    final group = (widget.guideData['group'] ?? '').toString().toLowerCase();
    return group.contains('babies') ||
        group.contains('alive-in-jesus.-babies') ||
        id.contains('aijbb') ||
        id.contains('-bb') ||
        id.contains('babies') ||
        title.contains('baby');
  }

  String _resolveDisplayDate(
    String title,
    String rawDate,
    String quarterlyId, {
    required bool babiesContext,
  }) {
    if (!babiesContext) return rawDate;

    final normalizedTitle = title.toLowerCase();
    final normalizedGuideTitle = (widget.guideData['title'] ?? '')
        .toString()
        .toLowerCase();
    final year = _extractYear(rawDate).isNotEmpty
        ? _extractYear(rawDate)
        : _extractYear(quarterlyId);

    final isParentOrTeacherGuide =
        normalizedGuideTitle.contains('parent book') ||
        normalizedGuideTitle.contains('teacher guide');
    if (isParentOrTeacherGuide) {
      return '';
    }

    if (normalizedTitle.contains('parent book') ||
        normalizedTitle.contains('teacher guide')) {
      return '';
    }

    if (normalizedTitle.contains('q1')) {
      return year.isNotEmpty
          ? 'January · February · March $year'
          : 'January · February · March';
    }
    if (normalizedTitle.contains('q2')) {
      return year.isNotEmpty
          ? 'April · May · June $year'
          : 'April · May · June';
    }
    if (normalizedTitle.contains('q3')) {
      return year.isNotEmpty
          ? 'July · August · September $year'
          : 'July · August · September';
    }
    if (normalizedTitle.contains('q4')) {
      return year.isNotEmpty
          ? 'October · November · December $year'
          : 'October · November · December';
    }

    // Many AIJ static guides return a placeholder publication date like 01/01/YYYY
    // for every section; hide it to avoid misleading date arrangement.
    if (_isPlaceholderDate(rawDate)) {
      return '';
    }

    return rawDate;
  }

  String _extractYear(String value) {
    final match = RegExp(r'(20\d{2})').firstMatch(value);
    return match?.group(1) ?? '';
  }

  bool _isPlaceholderDate(String value) {
    final v = value.trim();
    if (v.isEmpty) return true;
    return RegExp(r'^(0?1)[/-](0?1)[/-](20\d{2})$').hasMatch(v);
  }

  String _formatLessonDateDisplay(
    Lesson lesson,
    String cleanId, {
    required bool babiesContext,
  }) {
    // For babies context, use the special resolver
    if (babiesContext) {
      final standardDate = _resolveDisplayDate(
        lesson.title,
        lesson.startDate,
        cleanId,
        babiesContext: true,
      );
      if (standardDate.isNotEmpty && !_isPlaceholderDate(lesson.startDate)) {
        return standardDate;
      }
    }

    // Format as date range (works for all lesson types)
    final dateRange = _formatDateRange(lesson);
    if (dateRange != null) {
      return dateRange;
    }

    return lesson.startDate;
  }

  String? _formatDateRange(Lesson lesson) {
    if (lesson.startDate.isEmpty) {
      return null;
    }

    try {
      final startDate = _parseDate(lesson.startDate);
      if (startDate == null) return null;

      DateTime? endDate;
      if (lesson.endDate.isNotEmpty) {
        endDate = _parseDate(lesson.endDate);
      }

      // If no end date, assume 7-day lesson (Sabbath to Sabbath)
      endDate ??= startDate.add(const Duration(days: 6));

      // Format: "Jan 1 - 7, 2026" if same month, or "Jan 1 - Feb 7, 2026" if different
      final dateFormat = DateFormat('MMM d');
      final yearFormat = DateFormat('yyyy');

      final startFormatted = dateFormat.format(startDate);
      final startYear = yearFormat.format(startDate);
      final endFormatted = dateFormat.format(endDate);
      final endYear = yearFormat.format(endDate);

      if (startDate.month == endDate.month && startDate.year == endDate.year) {
        // Same month: "Jan 1 - 7, 2026"
        final endDay = endDate.day;
        return '$startFormatted - $endDay, $startYear';
      } else {
        // Different months: "Jan 1 - Feb 7, 2026"
        return '$startFormatted - $endFormatted, $endYear';
      }
    } catch (_) {
      return null;
    }
  }

  DateTime? _parseDate(String rawDate) {
    if (rawDate.isEmpty) return null;

    final cleaned = rawDate.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return null;

    // Try ISO format first
    final isoParsed = DateTime.tryParse(cleaned);
    if (isoParsed != null) return isoParsed;

    // Try common date formats
    const patterns = <String>[
      'dd/MM/yyyy',
      'd/MM/yyyy',
      'dd/M/yyyy',
      'd/M/yyyy',
      'yyyy-MM-dd',
      'MMMM d, yyyy',
      'MMM d, yyyy',
      'd MMMM yyyy',
      'd MMM yyyy',
    ];

    for (final pattern in patterns) {
      try {
        return DateFormat(pattern).parseStrict(cleaned);
      } catch (_) {
        continue;
      }
    }

    return null;
  }

  String _formatDateRangeFromMap(
    String cleanId,
    String rawStartDate,
    String rawEndDate,
    String title, {
    required bool babiesContext,
  }) {
    // For babies context, use the special resolver
    if (babiesContext) {
      final standardDate = _resolveDisplayDate(
        title,
        rawStartDate,
        cleanId,
        babiesContext: true,
      );
      if (standardDate.isNotEmpty && !_isPlaceholderDate(rawStartDate)) {
        return standardDate;
      }
    }

    // Format as date range (works for all lesson types)
    final dateRange = _formatDateRangeFromStrings(rawStartDate, rawEndDate);
    if (dateRange != null) {
      return dateRange;
    }

    return rawStartDate;
  }

  String? _formatDateRangeFromStrings(String rawStartDate, String rawEndDate) {
    if (rawStartDate.isEmpty) {
      return null;
    }

    try {
      final startDate = _parseDate(rawStartDate);
      if (startDate == null) return null;

      DateTime? endDate;
      if (rawEndDate.isNotEmpty) {
        endDate = _parseDate(rawEndDate);
      }

      // If no end date, assume 7-day lesson (Sabbath to Sabbath)
      endDate ??= startDate.add(const Duration(days: 6));

      // Format: "Jan 1 - 7, 2026" if same month, or "Jan 1 - Feb 7, 2026" if different
      final dateFormat = DateFormat('MMM d');
      final yearFormat = DateFormat('yyyy');

      final startFormatted = dateFormat.format(startDate);
      final startYear = yearFormat.format(startDate);
      final endFormatted = dateFormat.format(endDate);
      final endYear = yearFormat.format(endDate);

      if (startDate.month == endDate.month && startDate.year == endDate.year) {
        // Same month: "Jan 1 - 7, 2026"
        final endDay = endDate.day;
        return '$startFormatted - $endDay, $startYear';
      } else {
        // Different months: "Jan 1 - Feb 7, 2026"
        return '$startFormatted - $endFormatted, $endYear';
      }
    } catch (_) {
      return null;
    }
  }

  String _sanitizeImageUrl(String rawUrl, String idRaw) {
    final explicit = _expectedAijCoverById(idRaw);
    if (explicit != null) return explicit;

    final raw = rawUrl.trim();
    if (raw.isEmpty) {
      return _fallbackCoverById(idRaw);
    }

    String normalized = raw;
    if (raw.startsWith('//')) {
      normalized = 'https:$raw';
    } else if (raw.startsWith('/')) {
      normalized = 'https://sabbath-school.adventech.io$raw';
    } else if (!raw.startsWith('http://') && !raw.startsWith('https://')) {
      normalized = _resourceImageUrlForId(idRaw, raw);
    }

    if (_looksLikeImageUrl(normalized) &&
        !_isLikelyLeafAutoCoverUrl(normalized, idRaw)) {
      return normalized;
    }

    return _fallbackCoverById(idRaw);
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

  String _fallbackCoverById(String idRaw) {
    final explicit = _expectedAijCoverById(idRaw);
    if (explicit != null) return explicit;

    final id = idRaw.toLowerCase();
    final slug = _quarterlySlug(idRaw);
    final lang = _languageFromQuarterlyId(idRaw);
    if (id.contains('aij') || id.contains('zaij') || id.contains('yaij')) {
      return _resourceImageUrlForId(idRaw, 'cover.png');
    }
    if (id.contains('bb') && slug.isNotEmpty) {
      return 'https://sabbath-school.adventech.io/resources/$lang/aij/$slug/cover.png';
    }
    if (slug.isEmpty) return '';
    return 'https://sabbath-school.adventech.io/api/v1/$lang/$slug/cover.png';
  }

  String _resourceImageUrlForId(String idRaw, String imageFileName) {
    final slug = _quarterlySlug(idRaw);
    final lang = _languageFromQuarterlyId(idRaw);
    final file = imageFileName.trim();
    if (slug.isEmpty || file.isEmpty) return '';
    return 'https://sabbath-school.adventech.io/resources/$lang/aij/$slug/$file';
  }

  String _languageFromQuarterlyId(String idRaw) {
    final normalized = idRaw.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (normalized.isEmpty) return 'en';
    final parts = normalized.split('/');
    if (parts.length > 1 && RegExp(r'^[a-z]{2}$').hasMatch(parts.first)) {
      return parts.first.toLowerCase();
    }
    return 'en';
  }

  String _quarterlySlug(String idRaw) {
    final normalized = idRaw.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    if (normalized.isEmpty) return '';
    final parts = normalized.split('/');
    return parts.isEmpty ? normalized : parts.last;
  }

  String? _expectedAijCoverById(String idRaw) {
    final slug = _quarterlySlug(idRaw).toLowerCase();
    switch (slug) {
      case '2026-01-zaijprsg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr/assets/cover.png';
      case '2026-01-yaijprtgtg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr-tg/assets/cover.png';
      case '2026-01-zaijkdsg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd/assets/cover.png';
      case '2026-01-yaijkdtgtg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd-tg/assets/cover.png';
      case '2026-01-pr':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr/assets/cover.png';
      case '2026-01-pr-tg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-pr-tg/assets/cover.png';
      case '2026-01-kd':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd/assets/cover.png';
      case '2026-01-kd-tg':
        return 'https://sabbath-school-resources-assets.adventech.io/en/aij/2026-01-kd-tg/assets/cover.png';
      default:
        return null;
    }
  }

  bool _isLikelyLeafAutoCoverUrl(String url, String idRaw) {
    final normalizedId = idRaw.trim().toLowerCase();
    final parts = normalizedId.split('/');
    final slug = parts.isNotEmpty ? parts.last : normalizedId;
    final lowerUrl = url.toLowerCase();

    final isAijPkLeaf = RegExp(
      r'^\d{4}-\d{2}-(zaijprsg|yaijprtgtg|zaijkdsg|yaijkdtgtg)$',
    ).hasMatch(slug);
    if (!isAijPkLeaf) return false;

    return lowerUrl.contains('/$slug/') && lowerUrl.contains('/cover.');
  }

  String? _parentQuarterlyIdFromAijLeaf(String normalizedIdRaw) {
    final normalized = normalizedIdRaw.trim();
    final lower = normalized.toLowerCase();

    final primaryMatch = RegExp(
      r'^(en|sw)/(\d{4}-\d{2})-(zaijprsg|yaijprtgtg)$',
    ).firstMatch(lower);
    if (primaryMatch != null) {
      return '${primaryMatch.group(1)}/${primaryMatch.group(2)}-pr';
    }

    final kindergartenMatch = RegExp(
      r'^(en|sw)/(\d{4}-\d{2})-(zaijkdsg|yaijkdtgtg)$',
    ).firstMatch(lower);
    if (kindergartenMatch != null) {
      return '${kindergartenMatch.group(1)}/${kindergartenMatch.group(2)}-kd';
    }
    return null;
  }

  String _containerTitleFromQuarterlyId(
    String normalizedQuarterlyId,
    String fallbackTitle,
  ) {
    final lower = normalizedQuarterlyId.toLowerCase();
    final qMatch = RegExp(r'(\d{4})-(\d{2})').firstMatch(lower);
    final suffix = lower.split('/').last;
    if (qMatch == null) return fallbackTitle;

    final year = qMatch.group(1)!;
    final quarterRaw = qMatch.group(2)!;
    final quarterInt = int.tryParse(quarterRaw) ?? 0;
    final quarterLabel = quarterInt > 0 ? 'Quarter $quarterInt' : '';

    if (suffix.endsWith('-pr')) {
      return 'Primary Year A $quarterLabel $year'.trim();
    }
    if (suffix.endsWith('-kd')) {
      return 'Kindergarten Year A $quarterLabel $year'.trim();
    }
    return fallbackTitle;
  }
}

class _PdfResource {
  final String title;
  final String url;
  final String date;

  const _PdfResource({
    required this.title,
    required this.url,
    required this.date,
  });
}

class _PdfResourceTile extends StatefulWidget {
  final _PdfResource item;
  final int index;
  final String normalizedQuarterlyId;
  final bool isDark;

  const _PdfResourceTile({
    required this.item,
    required this.index,
    required this.normalizedQuarterlyId,
    required this.isDark,
  });

  @override
  State<_PdfResourceTile> createState() => _PdfResourceTileState();
}

class _PdfResourceTileState extends State<_PdfResourceTile> {
  static const PdfLessonCacheService _cacheService = PdfLessonCacheService();
  bool _isCached = false;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    _checkAndPrefetch();
  }

  Future<void> _checkAndPrefetch() async {
    try {
      final cached = await _cacheService.isCached(widget.item.url);
      if (!mounted) return;
      setState(() => _isCached = cached);
      if (!cached) await _prefetchIfNeeded();
    } catch (_) {
      // Prefetch is opportunistic. Opening the reader still handles retry.
    }
  }

  Future<void> _prefetchIfNeeded() async {
    if (_isCached || _isDownloading) return;
    setState(() => _isDownloading = true);
    try {
      await _cacheService.getCachedOrDownload(widget.item.url);
      if (!mounted) return;
      setState(() {
        _isCached = true;
        _isDownloading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final mutedColor = widget.isDark ? Colors.grey[400] : Colors.grey;

    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 8,
          ),
          leading: CircleAvatar(
            backgroundColor: widget.isDark ? Colors.white10 : Colors.grey[200],
            child: Text(
              "${widget.index + 1}",
              style: TextStyle(
                color: widget.isDark ? Colors.white : Colors.black,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          title: Text(
            widget.item.title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          subtitle: widget.item.date.isNotEmpty
              ? Text(widget.item.date, style: TextStyle(color: mutedColor))
              : null,
          trailing: _buildTrailing(colorScheme, mutedColor),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AliveInJesusReaderScreen(
                  lessonId: widget.normalizedQuarterlyId,
                  title: widget.item.title,
                  pdfUrl: widget.item.url,
                ),
              ),
            );
          },
        ),
        Divider(
          height: 1,
          indent: 70,
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ],
    );
  }

  Widget _buildTrailing(ColorScheme colorScheme, Color? mutedColor) {
    if (_isDownloading) {
      return SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: colorScheme.primary,
        ),
      );
    }
    if (_isCached) {
      return Icon(Icons.offline_pin_rounded, color: colorScheme.primary);
    }
    return Icon(Icons.chevron_right, size: 20, color: mutedColor);
  }
}
