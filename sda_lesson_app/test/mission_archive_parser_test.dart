import 'package:flutter_test/flutter_test.dart';
import 'package:sda_lesson_app/models/mission_quarterly.dart';
import 'package:sda_lesson_app/services/mission_archive_parser.dart';

void main() {
  const parser = MissionArchiveParser();
  const baseUrl =
      'http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/mission-story-archive.htm';

  test('uses PDF paths when an archive heading contains a stale year', () {
    const html = '''
      <div>
        <p><a href="../../ss_materials/mission/ams/mission_pdf/mqa-4th-quarter-2026.pdf">
          <img src="../../ss_materials/mission/ams/mission_covers/MS4Q-2026.jpg">
        </a></p>
        <h4>Adults/Youth Mission Story Weekly 4Q 2024</h4>
        <table>
          <tr><td><a href="../../ss_materials/mission/ams/ams_pdf_weekly/2026/AMS_4QWK1.pdf">Finding Family</a></td></tr>
          <tr><td><a href="../../ss_materials/mission/ams/ams_pdf_weekly/2065/AMS_4WK5.pdf">Broken source link</a></td></tr>
        </table>
      </div>
    ''';

    final issues = parser.parse(
      rawHtml: html,
      listingUrl: baseUrl,
      audience: MissionQuarterlyAudience.adultYouth,
      now: DateTime(2026, 10, 2),
    );

    expect(issues, hasLength(1));
    expect(issues.single.year, 2026);
    expect(issues.single.quarter, 4);
    expect(issues.single.stories, hasLength(1));
    expect(issues.single.stories.single.title, 'Finding Family');
    expect(issues.single.stories.single.date, '2026-10-03');
    expect(issues.single.originalPdfUrl, contains('mqa-4th-quarter-2026.pdf'));
  });

  test('rejects weekly links copied from the wrong quarter', () {
    const html = '''
      <div>
        <p><a href="../../ss_materials/mission/cms/cms_pdf/mcq-4th-quarter-2026.pdf">
          <img src="../../ss_materials/mission/cms/cms_covers/MS4Q-2026.jpg">
        </a></p>
        <h4>Children's Mission Story Weekly 4Q 2026</h4>
        <table>
          <tr><td><a href="../../ss_materials/mission/cms/cms_pdf_weekly/2026/CMS_3QWK1.pdf">Stale Q3 link</a></td></tr>
        </table>
      </div>
    ''';

    final issues = parser.parse(
      rawHtml: html,
      listingUrl: baseUrl,
      audience: MissionQuarterlyAudience.children,
      now: DateTime(2026, 10, 2),
    );

    expect(issues, hasLength(1));
    expect(issues.single.quarter, 4);
    expect(issues.single.stories, isEmpty);
    expect(issues.single.originalPdfUrl, contains('mcq-4th-quarter-2026.pdf'));
  });
}
