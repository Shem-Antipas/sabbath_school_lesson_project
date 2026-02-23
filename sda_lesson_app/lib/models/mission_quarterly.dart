enum MissionQuarterlyAudience { adultYouth, children }

class MissionQuarterlyIssue {
  final MissionQuarterlyAudience audience;
  final String title;
  final int year;
  final int quarter;
  final String humanDate;
  final String pdfUrl;
  final String sourceUrl;
  final String coverUrl;

  const MissionQuarterlyIssue({
    required this.audience,
    required this.title,
    required this.year,
    required this.quarter,
    required this.humanDate,
    required this.pdfUrl,
    required this.sourceUrl,
    required this.coverUrl,
  });

  int get sortKey => (year * 10) + quarter;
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
