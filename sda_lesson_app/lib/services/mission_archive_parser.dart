import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../models/mission_quarterly.dart';

/// Parses the SDRC Mission Story archive pages without trusting their display
/// headings. The archive occasionally contains stale heading years or weekly
/// links copied from another quarter, so the PDF paths are treated as the
/// canonical quarter/year identifiers.
class MissionArchiveParser {
  const MissionArchiveParser();

  List<MissionQuarterlyIssue> parse({
    required String rawHtml,
    required String listingUrl,
    required MissionQuarterlyAudience audience,
    DateTime? now,
  }) {
    final document = html_parser.parse(rawHtml);
    final current = now ?? DateTime.now();
    final currentQuarter = ((current.month - 1) ~/ 3) + 1;
    final currentKey = (current.year * 10) + currentQuarter;
    final issues = <String, MissionQuarterlyIssue>{};

    for (final heading in document.querySelectorAll('h4')) {
      final headingMatch = RegExp(
        r'\b([1-4])Q(?:\s+(20\d{2}))?\b',
        caseSensitive: false,
      ).firstMatch(_cleanText(heading.text));
      if (headingMatch == null) continue;

      final headingQuarter = int.tryParse(headingMatch.group(1) ?? '') ?? 0;
      final container = heading.parent;
      if (container == null) continue;

      final quarterlyAsset = _findQuarterlyAsset(
        container: container,
        listingUrl: listingUrl,
        audience: audience,
        expectedQuarter: headingQuarter,
      );
      final year =
          quarterlyAsset?.year ??
          int.tryParse(headingMatch.group(2) ?? '') ??
          0;
      final quarter = quarterlyAsset?.quarter ?? headingQuarter;
      if (year < 2025 || quarter < 1 || quarter > 4) continue;
      if ((year * 10) + quarter > currentKey) continue;

      final stories = _parseWeeklyStories(
        container: container,
        listingUrl: listingUrl,
        audience: audience,
        year: year,
        quarter: quarter,
      );
      final originalPdfUrl = quarterlyAsset?.pdfUrl ?? '';
      if (stories.isEmpty && originalPdfUrl.isEmpty) continue;

      final issue = MissionQuarterlyIssue(
        audience: audience,
        id: _issueId(year, quarter, audience),
        title: _issueTitle(year, quarter, audience),
        year: year,
        quarter: quarter,
        humanDate: 'Q$quarter $year',
        sourceUrl: listingUrl,
        coverUrl: quarterlyAsset?.coverUrl ?? '',
        originalPdfUrl: originalPdfUrl,
        stories: stories,
      );
      issues[issue.effectiveId] = issue;
    }

    final result = issues.values.toList()
      ..sort((a, b) => b.sortKey.compareTo(a.sortKey));
    return result;
  }

  _QuarterlyAsset? _findQuarterlyAsset({
    required dom.Element container,
    required String listingUrl,
    required MissionQuarterlyAudience audience,
    required int expectedQuarter,
  }) {
    final prefix = audience == MissionQuarterlyAudience.children
        ? 'mcq'
        : 'mqa';
    final pattern = RegExp(
      '$prefix-(1st|2nd|3rd|4th)-quarter-(20\\d{2})\\.pdf(?:[?#].*)?\$',
      caseSensitive: false,
    );

    for (final anchor in container.querySelectorAll('a[href]')) {
      final absolute = _absoluteUrl(
        anchor.attributes['href'] ?? '',
        listingUrl,
      );
      final match = pattern.firstMatch(absolute);
      if (match == null) continue;

      final quarter = _quarterFromOrdinal(match.group(1) ?? '');
      final year = int.tryParse(match.group(2) ?? '') ?? 0;
      if (quarter != expectedQuarter || year <= 0) continue;

      final image = anchor.querySelector('img[src]');
      final coverUrl = image == null
          ? ''
          : _absoluteUrl(image.attributes['src'] ?? '', listingUrl);
      return _QuarterlyAsset(
        year: year,
        quarter: quarter,
        pdfUrl: absolute,
        coverUrl: coverUrl,
      );
    }
    return null;
  }

  List<MissionQuarterlyStory> _parseWeeklyStories({
    required dom.Element container,
    required String listingUrl,
    required MissionQuarterlyAudience audience,
    required int year,
    required int quarter,
  }) {
    final prefix = audience == MissionQuarterlyAudience.children
        ? 'CMS'
        : 'AMS';
    final pattern = RegExp(
      '$prefix\\_([1-4])QWK(\\d{1,2})\\.pdf(?:[?#].*)?\$',
      caseSensitive: false,
    );
    final storiesByWeek = <int, MissionQuarterlyStory>{};

    final table = container.querySelector('table');
    if (table == null) return const <MissionQuarterlyStory>[];

    for (final anchor in table.querySelectorAll('a[href]')) {
      final absolute = _absoluteUrl(
        anchor.attributes['href'] ?? '',
        listingUrl,
      );
      final match = pattern.firstMatch(absolute);
      if (match == null) continue;

      final linkQuarter = int.tryParse(match.group(1) ?? '') ?? 0;
      final week = int.tryParse(match.group(2) ?? '') ?? 0;
      final linkYear = _yearFromPdfUrl(absolute);
      if (linkQuarter != quarter || linkYear != year || week < 1 || week > 13) {
        continue;
      }

      final title = _cleanText(anchor.text);
      final date = _sabbathDateForWeek(year, quarter, week);
      final issueId = _issueId(year, quarter, audience);
      storiesByWeek.putIfAbsent(
        week,
        () => MissionQuarterlyStory(
          id: '$issueId-week-${week.toString().padLeft(2, '0')}',
          year: year,
          quarter: quarter,
          audience: audience,
          weekNumber: week,
          title: title.isEmpty ? 'Week $week' : title,
          date: _dateOnly(date),
          slug:
              'sdrc-${audience == MissionQuarterlyAudience.children ? 'children' : 'youth-adult'}-$year-q$quarter-week-${week.toString().padLeft(2, '0')}',
          sourceUrl: listingUrl,
          filePath: '',
          pdfUrl: absolute,
          createdAt: DateTime.now().toUtc().toIso8601String(),
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    }

    return storiesByWeek.values.toList()
      ..sort((a, b) => a.weekNumber.compareTo(b.weekNumber));
  }

  int? _yearFromPdfUrl(String url) {
    final matches = RegExp(r'(?:^|/)(20\d{2})(?:/|$)').allMatches(url);
    if (matches.isEmpty) return null;
    return int.tryParse(matches.last.group(1) ?? '');
  }

  int _quarterFromOrdinal(String value) {
    return switch (value.toLowerCase()) {
      '1st' => 1,
      '2nd' => 2,
      '3rd' => 3,
      '4th' => 4,
      _ => 0,
    };
  }

  DateTime _sabbathDateForWeek(int year, int quarter, int week) {
    final firstMonth = ((quarter - 1) * 3) + 1;
    final firstDay = DateTime(year, firstMonth, 1);
    final daysUntilSaturday =
        (DateTime.saturday - firstDay.weekday + DateTime.daysPerWeek) %
        DateTime.daysPerWeek;
    return firstDay.add(Duration(days: daysUntilSaturday + ((week - 1) * 7)));
  }

  String _absoluteUrl(String raw, String baseUrl) {
    final value = raw.trim();
    if (value.isEmpty || value.startsWith('#')) return '';
    final base = Uri.tryParse(baseUrl);
    if (base == null) return value;
    return base.resolve(value).replace(fragment: '').toString();
  }

  String _cleanText(String value) {
    return value.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  String _issueId(int year, int quarter, MissionQuarterlyAudience audience) {
    final category = audience == MissionQuarterlyAudience.children
        ? 'children'
        : 'youth-adult';
    return '$year-Q$quarter-$category';
  }

  String _issueTitle(int year, int quarter, MissionQuarterlyAudience audience) {
    final label = audience == MissionQuarterlyAudience.children
        ? 'Children’s'
        : 'Youth & Adult';
    return '$label Mission Quarterly $year Q$quarter';
  }

  String _dateOnly(DateTime value) {
    return '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
  }
}

class _QuarterlyAsset {
  final int year;
  final int quarter;
  final String pdfUrl;
  final String coverUrl;

  const _QuarterlyAsset({
    required this.year,
    required this.quarter,
    required this.pdfUrl,
    required this.coverUrl,
  });
}
