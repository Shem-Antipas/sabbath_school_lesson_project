# Mission Quarterly Ingestion

Mission Quarterly content is bundled into app-owned assets before release. The
ingestion script supports two sources:

- Children: `https://adventistmission.org/mission-awareness/mission-quarterlies/children/articles`
- Youth & Adult: `https://adventistmission.org/mission-awareness/mission-quarterlies/youth-and-adult/articles`
- SDRC children weekly PDFs: `http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/childrens-mission-story-archive.htm`
- SDRC Youth & Adult weekly PDFs: `http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/mission-story-archive.htm`
- SDRC adult/youth quarterly PDF fallback page: `http://seventhdayresourcecentre.org/sdrc/weekly_updates/sabbath_school/ss-mission-story-slides.htm`

The app reads generated `library.json`, `quarter.yml`, optional `week-XX.md`,
and PDF metadata from `sda_lesson_app/assets/content/mission_quarterly/`, so the
library works offline once bundled or cached. At runtime it also refreshes the
two SDRC archive pages and can read the same `library.json` from Firebase
Storage:

```text
mission_quarterly/library.json
```

Adventist Mission can return `429` or a Vercel security checkpoint to app-style
HTTP clients, so it remains a fallback. SDRC is the primary live and ingestion
source because it exposes Children and Youth & Adult weekly PDF links. The app
validates the quarter and year encoded in every PDF path before displaying it,
merges new results with its local cache, and falls back to bundled content when
the source is unavailable. Cleartext HTTP is allowed only for the SDRC domain
on Android and iOS because that source does not provide a reliable HTTPS page.

## Run Ingestion

```bash
python3 tools/mission_quarterly_ingest.py
```

Useful options:

```bash
python3 tools/mission_quarterly_ingest.py --source sdrc
python3 tools/mission_quarterly_ingest.py --source adventist
python3 tools/mission_quarterly_ingest.py --source all
python3 tools/mission_quarterly_ingest.py --source sdrc --skip-pdf-check
python3 tools/mission_quarterly_ingest.py --no-download-images
python3 tools/mission_quarterly_ingest.py --create-pending 2026-Q4:children
python3 tools/mission_quarterly_ingest.py --create-pending 2026-Q4:youth_adult
```

The script is safe to run repeatedly. It rewrites generated `week-*.md` files
for each detected text-story quarter, rebuilds `quarter.yml`, and writes a root
`library.json` manifest from published article/PDF links, avoiding duplicates.

## Future Quarters

The scraper must never invent future Mission stories.

- Published story exists: scrape it.
- Story not published: skip it.
- Published SDRC weekly PDF exists: include that week as a PDF story.
- Hidden/commented SDRC links: skip them.
- Future quarter: no file is created unless you explicitly pass `--create-pending`.
- Pending placeholders use `status: pending` and `stories: []`.

When stories are later published, run the ingestion script again. The generated published quarter will replace the pending placeholder with real stories.

## Manual Covers

Automatic cover detection uses manual overrides first, then a suitable article image.

Edit:

```text
tools/mission_quarterly_covers.yml
```

Example:

```yaml
mission_covers:
  - id: 2026-Q1-children
    year: 2026
    quarter: Q1
    category: children
    coverImageUrl: "https://example.com/cover.jpg"
    source: manual
```

If cover detection fails, ingestion leaves the cover empty and logs a warning. The app falls back to a generated Mission Quarterly cover card.

## Remote Manifest

After successful ingestion, upload:

```text
sda_lesson_app/assets/content/mission_quarterly/library.json
```

to Firebase Storage:

```text
mission_quarterly/library.json
```

The app loads bundled content first, then local cache, then this Firebase Storage manifest. This avoids repeated direct requests to Adventist Mission from every app install.

## Optional Original PDFs

PDFs are optional. SDRC ingestion can fill these automatically when a published
quarterly PDF exists. You can also add either field manually to a generated
`quarter.yml` when you have an official PDF source:

```yaml
originalPdfUrl: "https://your-storage.example/mission.pdf"
originalPdfLocalPath: "original.pdf"
```

The reader shows an `Original PDF` button only when one of those fields is present.

Children weekly PDF stories use story-level fields:

```yaml
stories:
  - week: 1
    title: "A Girl Named TMI"
    pdfUrl: "http://seventhdayresourcecentre.org/..."
```

The app opens those through the same local PDF cache used by other Mission PDFs.

## Validate Content

```bash
python3 tools/mission_quarterly_validate.py
```

Validation checks:

- `quarter.yml` shape
- unique week numbers
- ascending dates
- required title/date/source/file fields
- markdown files exist and contain content
- pending quarters have no stories

Warnings such as missing covers or fewer than 13 stories do not stop the app.
