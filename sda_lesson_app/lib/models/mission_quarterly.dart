enum MissionQuarterlyAudience { adultYouth, children }

class MissionQuarterlyIssue {
  final MissionQuarterlyAudience audience;
  final String id;
  final String status;
  final String title;
  final int year;
  final int quarter;
  final String humanDate;
  final String pdfUrl;
  final String sourceUrl;
  final String coverUrl;
  final String localCoverPath;
  final String originalPdfUrl;
  final String originalPdfLocalPath;
  final List<MissionQuarterlyStory> stories;

  const MissionQuarterlyIssue({
    required this.audience,
    this.id = '',
    this.status = 'published',
    required this.title,
    required this.year,
    required this.quarter,
    required this.humanDate,
    this.pdfUrl = '',
    this.sourceUrl = '',
    this.coverUrl = '',
    this.localCoverPath = '',
    this.originalPdfUrl = '',
    this.originalPdfLocalPath = '',
    this.stories = const <MissionQuarterlyStory>[],
  });

  int get sortKey => (year * 10) + quarter;

  String get effectiveId =>
      id.isNotEmpty ? id : '$year-Q$quarter-${audience.name}';

  String get categoryKey => audience == MissionQuarterlyAudience.adultYouth
      ? 'youth_adult'
      : 'children';

  bool get isPending => status.toLowerCase() == 'pending';

  bool get hasStories => stories.isNotEmpty;

  bool get hasOriginalPdf =>
      originalPdfUrl.trim().isNotEmpty ||
      originalPdfLocalPath.trim().isNotEmpty ||
      pdfUrl.trim().isNotEmpty;

  String get effectivePdfUrl =>
      originalPdfUrl.trim().isNotEmpty ? originalPdfUrl : pdfUrl;
}

class MissionQuarterlyTopic {
  final String title;
  final int page;
  final String subtitle;

  const MissionQuarterlyTopic({
    required this.title,
    required this.page,
    this.subtitle = '',
  });
}

class MissionQuarterlyStory {
  final String id;
  final int year;
  final int quarter;
  final MissionQuarterlyAudience audience;
  final int weekNumber;
  final String title;
  final String date;
  final String slug;
  final String sourceUrl;
  final String filePath;
  final String pdfUrl;
  final String localPdfPath;
  final String heroImageUrl;
  final String localHeroImagePath;
  final String markdownContent;
  final String originalHtmlBackup;
  final String createdAt;
  final String updatedAt;

  const MissionQuarterlyStory({
    required this.id,
    required this.year,
    required this.quarter,
    required this.audience,
    required this.weekNumber,
    required this.title,
    required this.date,
    required this.slug,
    required this.sourceUrl,
    required this.filePath,
    this.pdfUrl = '',
    this.localPdfPath = '',
    this.heroImageUrl = '',
    this.localHeroImagePath = '',
    this.markdownContent = '',
    this.originalHtmlBackup = '',
    this.createdAt = '',
    this.updatedAt = '',
  });

  bool get hasTextContent =>
      markdownContent.trim().isNotEmpty || filePath.trim().isNotEmpty;

  bool get hasPdf => pdfUrl.trim().isNotEmpty || localPdfPath.trim().isNotEmpty;

  String get effectivePdfUrl => pdfUrl.trim();
}

class MissionQuarterlyStoryContent {
  final MissionQuarterlyStory story;
  final String markdownContent;
  final String originalHtmlBackup;

  const MissionQuarterlyStoryContent({
    required this.story,
    required this.markdownContent,
    this.originalHtmlBackup = '',
  });
}
