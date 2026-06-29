import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../models/mission_quarterly.dart';
import 'mission_quarterly_service.dart';
import 'pdf_lesson_cache_service.dart';

class MissionQuarterlyPdfCacheService {
  static const String _cacheFolderName = 'mission_quarterly_pdfs';

  const MissionQuarterlyPdfCacheService();

  PdfLessonCacheService get _pdfCacheService =>
      const PdfLessonCacheService(cacheFolderName: _cacheFolderName);

  Future<File> cacheIssuePdf(MissionQuarterlyIssue issue) {
    final localPdf = issue.originalPdfLocalPath.trim();
    if (localPdf.isNotEmpty && !localPdf.startsWith('http')) {
      return _cacheIssuePdfFromAssetOrNetwork(issue, localPdf);
    }

    return _downloadIssuePdf(issue);
  }

  Future<File> _cacheIssuePdfFromAssetOrNetwork(
    MissionQuarterlyIssue issue,
    String localPdf,
  ) async {
    try {
      return await _localPdfAssetFile(localPdf, issue.effectiveId);
    } catch (e) {
      return _downloadIssuePdf(issue, e);
    }
  }

  Future<File> _downloadIssuePdf(
    MissionQuarterlyIssue issue, [
    Object? previousError,
  ]) {
    final url = issue.effectivePdfUrl.trim();
    if (url.isEmpty) {
      return Future<File>.error(
        StateError(
          previousError == null
              ? 'No Original PDF is configured for this Mission issue.'
              : 'No Original PDF is configured for this Mission issue. $previousError',
        ),
      );
    }

    return _pdfCacheService.getCachedOrDownload(
      url,
      headers: MissionQuarterlyService.pdfRequestHeaders,
    );
  }

  Future<File> cacheStoryPdf(MissionQuarterlyStory story) {
    final localPdf = story.localPdfPath.trim();
    if (localPdf.isNotEmpty && !localPdf.startsWith('http')) {
      return _cacheStoryPdfFromAssetOrNetwork(story, localPdf);
    }

    return _downloadStoryPdf(story);
  }

  Future<File> _cacheStoryPdfFromAssetOrNetwork(
    MissionQuarterlyStory story,
    String localPdf,
  ) async {
    try {
      return await _localPdfAssetFile(localPdf, story.id);
    } catch (e) {
      return _downloadStoryPdf(story, e);
    }
  }

  Future<File> _downloadStoryPdf(
    MissionQuarterlyStory story, [
    Object? previousError,
  ]) {
    final url = story.effectivePdfUrl;
    if (url.isEmpty) {
      return Future<File>.error(
        StateError(
          previousError == null
              ? 'No PDF is configured for this Mission story.'
              : 'No PDF is configured for this Mission story. $previousError',
        ),
      );
    }

    return _pdfCacheService.getCachedOrDownload(
      url,
      headers: MissionQuarterlyService.pdfRequestHeaders,
    );
  }

  Future<File> cacheFullIssue(MissionQuarterlyIssue issue) {
    if (_pdfStories(issue).isNotEmpty) {
      return cacheCombinedStoriesPdf(issue);
    }
    return cacheIssuePdf(issue);
  }

  Future<bool> isFullIssueCached(MissionQuarterlyIssue issue) async {
    final stories = _pdfStories(issue);
    if (stories.isNotEmpty) {
      final file = await _combinedStoryPdfFile(issue, stories);
      return file.existsSync() && file.lengthSync() > 1024;
    }

    if (issue.hasOriginalPdf) {
      final localPdf = issue.originalPdfLocalPath.trim();
      if (localPdf.isNotEmpty && !localPdf.startsWith('http')) {
        try {
          final data = await rootBundle.load(localPdf);
          if (data.lengthInBytes > 0) return true;
        } catch (_) {
          // Fall through to the remote cache check below.
        }
      }

      final url = issue.effectivePdfUrl.trim();
      return url.isNotEmpty && await _pdfCacheService.isCached(url);
    }

    return false;
  }

  Future<File> cacheCombinedStoriesPdf(
    MissionQuarterlyIssue issue, {
    void Function(int completed, int total, MissionQuarterlyStory story)?
    onStoryCached,
  }) async {
    final pdfStories = _pdfStories(issue);
    if (pdfStories.isEmpty) {
      return Future<File>.error(
        StateError('No weekly PDFs are configured for this Mission issue.'),
      );
    }

    final combinedFile = await _combinedStoryPdfFile(issue, pdfStories);
    if (await combinedFile.exists() && await combinedFile.length() > 1024) {
      return combinedFile;
    }

    final output = PdfDocument();
    output.pageSettings.margins.all = 0;
    try {
      for (var storyIndex = 0; storyIndex < pdfStories.length; storyIndex++) {
        final story = pdfStories[storyIndex];
        final storyFile = await cacheStoryPdf(story);
        onStoryCached?.call(storyIndex + 1, pdfStories.length, story);

        final source = PdfDocument(inputBytes: await storyFile.readAsBytes());
        try {
          for (var pageIndex = 0; pageIndex < source.pages.count; pageIndex++) {
            final template = source.pages[pageIndex].createTemplate();
            output.pageSettings.size = template.size;
            final page = output.pages.add();
            page.graphics.drawPdfTemplate(template, Offset.zero, template.size);
          }
        } finally {
          source.dispose();
        }
      }

      final bytes = await output.save();
      await combinedFile.writeAsBytes(bytes, flush: false);
      return combinedFile;
    } finally {
      output.dispose();
    }
  }

  List<MissionQuarterlyStory> _pdfStories(MissionQuarterlyIssue issue) {
    return [...issue.stories.where((story) => story.hasPdf)]
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
  }

  Future<File> _combinedStoryPdfFile(
    MissionQuarterlyIssue issue,
    List<MissionQuarterlyStory> pdfStories,
  ) async {
    final folder = await _supportFolder();
    final signature = pdfStories
        .map(
          (story) =>
              '${story.weekNumber}:${story.effectivePdfUrl}:${story.localPdfPath}',
        )
        .join('|');
    final cacheName =
        'combined_${_safePdfCacheName(issue.effectiveId)}_${_stableHash(signature)}.pdf';
    return File('${folder.path}/$cacheName');
  }

  Future<File> _localPdfAssetFile(String assetPath, String cacheName) async {
    final data = await rootBundle.load(assetPath);
    final folder = await _supportFolder();
    final safeName = _safePdfCacheName(cacheName);
    final file = File('${folder.path}/$safeName.pdf');
    if (!await file.exists() || await file.length() != data.lengthInBytes) {
      await file.writeAsBytes(data.buffer.asUint8List(), flush: false);
    }
    return file;
  }

  Future<Directory> _supportFolder() async {
    final dir = await getApplicationSupportDirectory();
    final folder = Directory('${dir.path}/$_cacheFolderName');
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return folder;
  }

  String _safePdfCacheName(String value) {
    return value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
  }

  int _stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final codeUnit in value.codeUnits) {
      hash ^= codeUnit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
