import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_cached_pdfview/flutter_cached_pdfview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../models/lesson_content.dart' as reader;
import '../providers/data_providers.dart';
import '../widgets/app_ui.dart';
import '../widgets/skeleton_loader.dart';

class OriginalLessonLayoutScreen extends ConsumerWidget {
  final String parentLessonIndex;
  final String lessonTitle;
  final String? initialTabTitle;

  const OriginalLessonLayoutScreen({
    super.key,
    required this.parentLessonIndex,
    required this.lessonTitle,
    this.initialTabTitle,
  });

  bool _matchesSupplementaryTitle(String title, String keyword) {
    final normalized = title.trim().toLowerCase();
    return normalized.contains(keyword);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncParent = ref.watch(lessonContentProvider(parentLessonIndex));
    final lang = ref.watch(languageProvider);

    return asyncParent.when(
      loading: () => Scaffold(
        appBar: buildStandardAppBar(
          context: context,
          title: const Text('Original Layout'),
        ),
        body: const AppSkeletonLoader(
          layout: SkeletonLayout.reader,
          itemCount: 8,
        ),
      ),
      error: (error, stack) => Scaffold(
        appBar: buildStandardAppBar(
          context: context,
          title: const Text('Original Layout'),
        ),
        body: const AppEmptyState(
          icon: Icons.picture_as_pdf_outlined,
          title: 'Original layout unavailable',
          subtitle:
              'We could not load the original lesson resources right now.',
        ),
      ),
      data: (parentContent) {
        return FutureBuilder<List<_OriginalLayoutTab>>(
          future: _buildTabs(parentContent: parentContent, language: lang),
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return Scaffold(
                appBar: buildStandardAppBar(
                  context: context,
                  title: const Text('Original Layout'),
                ),
                body: const AppSkeletonLoader(
                  layout: SkeletonLayout.reader,
                  itemCount: 8,
                ),
              );
            }

            final tabs = snapshot.data ?? <_OriginalLayoutTab>[];
            if (tabs.isEmpty) {
              return Scaffold(
                appBar: buildStandardAppBar(
                  context: context,
                  title: const Text('Original Layout'),
                ),
                body: Column(
                  children: [
                    Expanded(
                      child: AppEmptyState(
                        icon: Icons.picture_as_pdf_outlined,
                        title: lessonTitle,
                        subtitle:
                            'No scoped original-layout PDF is available for this weekly lesson yet.',
                      ),
                    ),
                  ],
                ),
              );
            }

            final initialIndex = _resolveInitialTabIndex(tabs, initialTabTitle);
            final colorScheme = Theme.of(context).colorScheme;
            final appBarForeground =
                Theme.of(context).appBarTheme.foregroundColor ??
                colorScheme.onPrimary;

            return DefaultTabController(
              length: tabs.length,
              initialIndex: initialIndex,
              child: Scaffold(
                appBar: buildStandardAppBar(
                  context: context,
                  title: const Text('Original Layout'),
                  bottom: TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelColor: appBarForeground,
                    unselectedLabelColor: appBarForeground.withValues(
                      alpha: 0.68,
                    ),
                    indicatorColor: appBarForeground,
                    labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                    tabs: tabs.map((tab) => Tab(text: tab.title)).toList(),
                  ),
                ),
                body: TabBarView(
                  physics: const NeverScrollableScrollPhysics(),
                  children: tabs
                      .map((tab) => _OriginalLayoutTabView(tab: tab))
                      .toList(),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<List<_OriginalLayoutTab>> _buildTabs({
    required reader.LessonContent parentContent,
    required String language,
  }) async {
    final tabs = <_OriginalLayoutTab>[];
    final days = parentContent.days ?? <reader.Day>[];
    final hasHope = days.any(
      (d) => _matchesSupplementaryTitle(d.title, 'hope sabbath school'),
    );
    final hasTalking = days.any(
      (d) => _matchesSupplementaryTitle(d.title, 'talking points'),
    );

    final preferredLessonTitle =
        parentContent.lesson?.title.trim().isNotEmpty == true
        ? parentContent.lesson!.title
        : lessonTitle;
    final adventechResourceLinks = await _fetchAdventechPdfLinks(
      parentLessonIndex,
      language,
      preferredLessonTitle: preferredLessonTitle,
    );
    final needsWebFallback =
        adventechResourceLinks.isEmpty ||
        adventechResourceLinks['lessonPdf'] == null ||
        (hasHope && adventechResourceLinks['hopeOutline'] == null) ||
        (hasTalking && adventechResourceLinks['talkingPoints'] == null);
    final webResourceLinks = needsWebFallback
        ? await _fetchSabbathSchoolResourceLinks(parentLessonIndex)
        : const <String, String>{};
    final resourceLinks = <String, String>{
      ...webResourceLinks,
      ...adventechResourceLinks,
    };

    final mainPdfUrl =
        resourceLinks['lessonPdf'] ?? _fallbackLessonPdfUrl(parentLessonIndex);
    final issuePdfUrl = resourceLinks['issuePdf'];

    tabs.add(_OriginalLayoutTab(title: lessonTitle, pdfUrl: mainPdfUrl));

    if (_isFirstLesson(parentLessonIndex) &&
        issuePdfUrl != null &&
        !_samePdf(issuePdfUrl, mainPdfUrl)) {
      tabs.add(_OriginalLayoutTab(title: 'Current Issue', pdfUrl: issuePdfUrl));
    }

    if (hasHope || resourceLinks['hopeOutline'] != null) {
      tabs.add(
        _OriginalLayoutTab(
          title: 'Hope Sabbath School Outline',
          pdfUrl: resourceLinks['hopeOutline'],
        ),
      );
    }

    final talkingPointsPdf =
        resourceLinks['talkingPoints'] ??
        _fallbackTalkingPointsPdfUrl(parentLessonIndex);
    if (hasTalking ||
        resourceLinks['talkingPoints'] != null ||
        talkingPointsPdf.isNotEmpty) {
      tabs.add(
        _OriginalLayoutTab(title: 'Talking Points', pdfUrl: talkingPointsPdf),
      );
    }

    return tabs;
  }

  Future<Map<String, String>> _fetchAdventechPdfLinks(
    String lessonIndex,
    String fallbackLanguage, {
    required String preferredLessonTitle,
  }) async {
    final parts = lessonIndex.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) return const <String, String>{};

    final lang = parts.first.trim().isNotEmpty
        ? parts.first.trim()
        : fallbackLanguage.trim();
    final qid = parts[1].trim();
    final lessonId = parts[2].trim();

    final uri = Uri.https(
      'sabbath-school.adventech.io',
      '/api/v2/$lang/quarterlies/$qid/lessons/$lessonId/index.json',
    );

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return const <String, String>{};

      final decoded = json.decode(response.body);
      if (decoded is! Map<String, dynamic>) return const <String, String>{};
      final pdfs = decoded['pdfs'];
      if (pdfs is! List) return const <String, String>{};

      final links = <String, String>{};
      String? firstGeneralPdf;
      String? firstLessonLikePdf;
      String? preferredLessonPdf;

      for (final item in pdfs) {
        if (item is! Map) continue;
        final title = (item['title'] ?? '').toString().trim();
        final lowerTitle = title.toLowerCase();
        final src = (item['src'] ?? item['url'] ?? item['target'] ?? '')
            .toString()
            .trim();
        if (!_isValidPdfUrl(src)) continue;

        if (lowerTitle.contains('hope sabbath school')) {
          links['hopeOutline'] = src;
        } else if (lowerTitle.contains('talking points') ||
            lowerTitle.contains('lesson questions')) {
          links['talkingPoints'] = src;
        } else {
          firstGeneralPdf ??= src;
          if (_looksLikeIssueFrontMatter(title)) {
            links.putIfAbsent('issuePdf', () => src);
          } else {
            firstLessonLikePdf ??= src;
          }
          if (_titlesMatch(title, preferredLessonTitle)) {
            preferredLessonPdf = src;
          }
        }
      }

      final resolvedLessonPdf =
          preferredLessonPdf ?? firstLessonLikePdf ?? firstGeneralPdf;
      if (resolvedLessonPdf != null) {
        links['lessonPdf'] = resolvedLessonPdf;
      }

      return links;
    } catch (e) {
      debugPrint('Adventech talking-points PDF lookup failed: $e');
      return const <String, String>{};
    }
  }

  bool _isValidPdfUrl(String value) {
    final lower = value.toLowerCase();
    return (lower.startsWith('http://') || lower.startsWith('https://')) &&
        lower.contains('.pdf');
  }

  bool _isFirstLesson(String lessonIndex) {
    final parts = lessonIndex.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) return false;
    final lessonId = parts[2].trim().toLowerCase();
    return lessonId == '1' || lessonId == '01';
  }

  bool _samePdf(String left, String right) {
    return left.trim().toLowerCase() == right.trim().toLowerCase();
  }

  bool _looksLikeIssueFrontMatter(String title) {
    final normalized = _normalizeResourceTitle(title);
    return normalized == 'introduction' ||
        normalized.contains('current issue') ||
        normalized.contains('contents') ||
        normalized.contains('preliminary') ||
        normalized.contains('how to use');
  }

  bool _titlesMatch(String resourceTitle, String lessonTitle) {
    final left = _normalizeResourceTitle(resourceTitle);
    final right = _normalizeResourceTitle(lessonTitle);
    if (left.isEmpty || right.isEmpty) return false;
    return left == right || left.contains(right) || right.contains(left);
  }

  String _normalizeResourceTitle(String title) {
    return title
        .toLowerCase()
        .replaceAll('’', "'")
        .replaceAll('‘', "'")
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  int _resolveInitialTabIndex(
    List<_OriginalLayoutTab> tabs,
    String? desiredTitle,
  ) {
    final normalized = desiredTitle?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) return 0;
    final index = tabs.indexWhere(
      (tab) => tab.title.trim().toLowerCase() == normalized,
    );
    return index >= 0 ? index : 0;
  }

  Uri _sabbathSchoolPageUri(String lessonIndex, {required String video}) {
    final parts = lessonIndex.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) {
      return Uri.parse('https://sabbath-school.adventech.io/$lessonIndex');
    }

    final qid = parts[1];
    final lessonId = parts[2];
    final quarterParts = qid.split('-');
    if (quarterParts.length < 2) {
      return Uri.parse('https://sabbath-school.adventech.io/$lessonIndex');
    }

    final year = quarterParts[0];
    final quarter = quarterParts[1];
    final lang = parts.first.toLowerCase() == 'en' ? '1' : '1';

    return Uri.https('www.sabbath.school', '/Lesson', {
      'lang': lang,
      'lesson': int.tryParse(lessonId)?.toString() ?? lessonId,
      'quarter': int.tryParse(quarter)?.toString() ?? quarter,
      'video': video,
      'year': year,
    });
  }

  Future<Map<String, String>> _fetchSabbathSchoolResourceLinks(
    String lessonIndex,
  ) async {
    final uri = _sabbathSchoolPageUri(lessonIndex, video: 'ssp');
    try {
      final response = await http.get(uri);
      if (response.statusCode != 200) return const <String, String>{};

      final body = response.body;
      return <String, String>{
        if (_extractResourceLink(body, 'Lesson PDF') != null)
          'lessonPdf': _extractResourceLink(body, 'Lesson PDF')!,
        if (_extractResourceLink(body, 'Lesson Hope Outline') != null)
          'hopeOutline': _extractResourceLink(body, 'Lesson Hope Outline')!,
        if (_extractResourceLink(body, 'Lesson Questions') != null)
          'talkingPoints': _extractResourceLink(body, 'Lesson Questions')!,
      };
    } catch (_) {
      return const <String, String>{};
    }
  }

  String? _extractResourceLink(String html, String label) {
    final anchors = RegExp(
      r'''<a\b[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>''',
      caseSensitive: false,
      dotAll: true,
    ).allMatches(html);

    for (final match in anchors) {
      final href = match.group(1)?.trim();
      final anchorHtml = match.group(2) ?? '';
      final text = anchorHtml
          .replaceAll(RegExp(r'<[^>]+>'), ' ')
          .replaceAll('&nbsp;', ' ')
          .replaceAll('&amp;', '&')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .toLowerCase();
      if (href == null || href.isEmpty) continue;
      if (!text.contains(label.toLowerCase())) continue;

      return Uri.parse(href).isAbsolute
          ? href
          : Uri.parse('https://www.sabbath.school').resolve(href).toString();
    }

    return null;
  }

  String _fallbackLessonPdfUrl(String lessonIndex) {
    final parts = lessonIndex.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) return '';
    final qid = parts[1];
    final lessonId = parts[2].padLeft(2, '0');
    final quarterParts = qid.split('-');
    if (quarterParts.length < 2) return '';
    final year = quarterParts[0];
    final quarter =
        int.tryParse(quarterParts[1])?.toString() ?? quarterParts[1];
    final year2 = year.substring(year.length - 2);
    return 'https://www.sabbath.school/SSchool/$year/$quarter/ALQ$quarter${year2}_$lessonId.pdf';
  }

  String _fallbackTalkingPointsPdfUrl(String lessonIndex) {
    final parts = lessonIndex.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.length < 3) return '';
    final qid = parts[1];
    final lessonId = parts[2].padLeft(2, '0');
    final quarterParts = qid.split('-');
    if (quarterParts.length < 2) return '';
    final year = quarterParts[0];
    final quarter =
        int.tryParse(quarterParts[1])?.toString() ?? quarterParts[1];
    return 'https://www.fustero.es/questions_${year}t$quarter$lessonId.pdf';
  }
}

class _OriginalLayoutTab {
  final String title;
  final String? pdfUrl;

  const _OriginalLayoutTab({required this.title, this.pdfUrl});
}

class _OriginalLayoutTabView extends StatelessWidget {
  final _OriginalLayoutTab tab;

  const _OriginalLayoutTabView({required this.tab});

  @override
  Widget build(BuildContext context) {
    final pdfUrl = tab.pdfUrl?.trim() ?? '';
    if (pdfUrl.isEmpty) {
      return Column(
        children: [
          Expanded(
            child: AppEmptyState(
              icon: Icons.picture_as_pdf_outlined,
              title: '${tab.title} unavailable',
              subtitle:
                  'This weekly section does not expose an in-app PDF yet.',
            ),
          ),
        ],
      );
    }

    return PDF(
      enableSwipe: true,
      swipeHorizontal: false,
      autoSpacing: true,
      pageFling: true,
      pageSnap: false,
      fitEachPage: false,
      fitPolicy: FitPolicy.WIDTH,
      gestureRecognizers: <Factory<OneSequenceGestureRecognizer>>{
        Factory<OneSequenceGestureRecognizer>(() => EagerGestureRecognizer()),
      },
    ).fromUrl(
      pdfUrl,
      placeholder: (progress) => Center(
        child: Text('Loading ${tab.title}: ${progress.toStringAsFixed(0)}%'),
      ),
      errorWidget: (_) => AppEmptyState(
        icon: Icons.picture_as_pdf_outlined,
        title: tab.title,
        subtitle: 'The scoped PDF could not be rendered in-app.',
      ),
    );
  }
}
