#!/usr/bin/env python3
"""Ingest Adventist Mission Quarterly stories into bundled app assets.

The script only stores article pages that actually exist on Adventist Mission.
It does not fabricate future stories or synthesize PDF URLs.
"""

from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import os
import re
import ssl
import sys
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, field
from pathlib import Path
from typing import Iterable


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_OUTPUT = ROOT / "sda_lesson_app" / "assets" / "content" / "mission_quarterly"
DEFAULT_COVER_CONFIG = ROOT / "tools" / "mission_quarterly_covers.yml"
DEFAULT_LOG = ROOT / "tools" / "logs" / "mission_quarterly_ingestion.log"

CATEGORIES = {
    "children": "https://adventistmission.org/mission-awareness/mission-quarterlies/children/articles",
    "youth_adult": "https://adventistmission.org/mission-awareness/mission-quarterlies/youth-and-adult/articles",
}

SDRC_CHILDREN_ARCHIVE_URL = (
    "http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/"
    "childrens-mission-story-archive.htm"
)
SDRC_ADULT_ARCHIVE_URL = (
    "http://seventhdayresourcecentre.org/sdrc/weekly_updates/qtrly_udts/"
    "mission-story-archive.htm"
)
SDRC_MISSION_SLIDES_URL = (
    "http://seventhdayresourcecentre.org/sdrc/weekly_updates/sabbath_school/"
    "ss-mission-story-slides.htm"
)

SSL_CONTEXT: ssl.SSLContext | None = None

MONTHS = {
    "january": 1,
    "february": 2,
    "march": 3,
    "april": 4,
    "may": 5,
    "june": 6,
    "july": 7,
    "august": 8,
    "september": 9,
    "october": 10,
    "november": 11,
    "december": 12,
}


@dataclass
class Story:
    year: int
    quarter: int
    category: str
    title: str
    date: dt.date
    slug: str
    source_url: str
    markdown: str
    hero_image_url: str = ""
    local_hero_image: str = ""
    pdf_url: str = ""
    local_pdf_path: str = ""
    original_html_backup: str = ""
    week: int = 0
    created_at: str = ""
    updated_at: str = ""

    @property
    def quarter_id(self) -> str:
        return f"{self.year}-Q{self.quarter}-{self.category_slug}"

    @property
    def category_slug(self) -> str:
        return "youth-adult" if self.category == "youth_adult" else self.category

    @property
    def id(self) -> str:
        return f"{self.quarter_id}-week-{self.week:02d}"


@dataclass
class QuarterAssets:
    source_url: str = ""
    cover_url: str = ""
    original_pdf_url: str = ""


@dataclass
class Log:
    lines: list[str] = field(default_factory=list)

    def write(self, message: str) -> None:
        line = f"[{dt.datetime.now().isoformat(timespec='seconds')}] {message}"
        self.lines.append(line)
        print(line)

    def save(self, path: Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n".join(self.lines) + "\n", encoding="utf-8")


def http_get(url: str, timeout: int = 30) -> bytes:
    request = urllib.request.Request(
        url,
        headers={
            "User-Agent": (
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36"
            ),
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
        },
    )
    with urllib.request.urlopen(request, timeout=timeout, context=SSL_CONTEXT) as response:
        return response.read()


def remote_pdf_available(url: str, log: Log, timeout: int = 20) -> bool:
    if not url:
        return False
    request = urllib.request.Request(
        url,
        headers={
            "User-Agent": (
                "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
                "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125 Safari/537.36"
            ),
            "Accept": "application/pdf,*/*;q=0.8",
            "Range": "bytes=0-15",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=timeout, context=SSL_CONTEXT) as response:
            status = response.getcode()
            content_type = response.headers.get("Content-Type", "").lower()
            probe = response.read(16)
    except urllib.error.HTTPError as exc:
        log.write(f"PDF unavailable ({exc.code}): {url}")
        return False
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"PDF probe failed: {url} ({exc})")
        return False

    if status < 200 or status >= 300:
        log.write(f"PDF unavailable ({status}): {url}")
        return False
    if "pdf" in content_type or probe.startswith(b"%PDF"):
        return True

    log.write(f"PDF probe did not return PDF content: {url} ({content_type or 'unknown content type'})")
    return False


def absolute_url(href: str, base: str) -> str:
    href = html.unescape(href.strip())
    if not href or href.startswith("#") or href.startswith("mailto:") or href.startswith("tel:"):
        return ""
    return urllib.parse.urljoin(base, href)


def clean_text(value: str) -> str:
    value = re.sub(r"<script\b.*?</script>", " ", value, flags=re.I | re.S)
    value = re.sub(r"<style\b.*?</style>", " ", value, flags=re.I | re.S)
    value = re.sub(r"<[^>]+>", " ", value)
    return html.unescape(re.sub(r"\s+", " ", value).strip())


def is_security_checkpoint(raw_html: str) -> bool:
    lower = raw_html.lower()
    return (
        "vercel security checkpoint" in lower
        or "/.well-known/vercel/security" in lower
        or "we're verifying your browser" in lower
        or "enable javascript to continue" in lower
    )


def slug_from_url(url: str) -> str:
    path = urllib.parse.urlparse(url).path.strip("/")
    slug = path.split("/")[-1] if path else ""
    return re.sub(r"[^a-z0-9._-]+", "-", slug.lower()).strip("-")


def quarter_for_date(value: dt.date) -> int:
    return ((value.month - 1) // 3) + 1


def quarter_key(year: int, quarter: int, category: str) -> tuple[int, int, str]:
    return (year, quarter, category)


def quarter_id(year: int, quarter: int, category: str) -> str:
    category_slug = "youth-adult" if category == "youth_adult" else category
    return f"{year}-Q{quarter}-{category_slug}"


def first_sabbath_for_quarter(year: int, quarter: int) -> dt.date:
    first_month = ((quarter - 1) * 3) + 1
    first_day = dt.date(year, first_month, 1)
    return first_day + dt.timedelta(days=(5 - first_day.weekday()) % 7)


def sabbath_date_for_week(year: int, quarter: int, week: int) -> dt.date:
    return first_sabbath_for_quarter(year, quarter) + dt.timedelta(days=(week - 1) * 7)


def strip_html_comments(raw_html: str) -> str:
    return re.sub(r"<!--.*?-->", " ", raw_html, flags=re.S)


def parse_date(value: str) -> dt.date | None:
    value = html.unescape(value).strip()
    if not value:
        return None
    value = re.sub(r"\s+", " ", value)

    iso = re.match(r"^(\d{4})-(\d{2})-(\d{2})", value)
    if iso:
        return dt.date(int(iso.group(1)), int(iso.group(2)), int(iso.group(3)))

    long_date = re.search(
        r"\b("
        + "|".join(MONTHS.keys())
        + r")\s+(\d{1,2}),\s+(\d{4})\b",
        value,
        flags=re.I,
    )
    if long_date:
        return dt.date(
            int(long_date.group(3)),
            MONTHS[long_date.group(1).lower()],
            int(long_date.group(2)),
        )
    return None


def year_from_mission_story_url(url: str) -> int | None:
    slug = slug_from_url(url)
    match = re.match(r"^[ac](\d{2})\d+$", slug)
    if not match:
        return None
    return 2000 + int(match.group(1))


def parse_sabbath_story_date(raw_html: str, url: str) -> dt.date | None:
    year = year_from_mission_story_url(url)
    if year is None:
        year_match = re.search(r"\b(20\d{2})\b", clean_text(raw_html[:12000]))
        year = int(year_match.group(1)) if year_match else None
    if year is None:
        return None

    match = re.search(
        r"(?:story is for Sabbath|Sabbath),?\s+("
        + "|".join(MONTHS.keys())
        + r")\s+(\d{1,2})",
        clean_text(raw_html),
        flags=re.I,
    )
    if not match:
        return None
    return dt.date(year, MONTHS[match.group(1).lower()], int(match.group(2)))


def extract_meta(raw_html: str, *names: str) -> str:
    for name in names:
        pattern = (
            r'<meta\s+(?:property|name)=["\']'
            + re.escape(name)
            + r'["\']\s+content=["\'](.*?)["\']'
        )
        match = re.search(pattern, raw_html, flags=re.I | re.S)
        if match:
            return html.unescape(match.group(1).strip())
        pattern = (
            r'<meta\s+content=["\'](.*?)["\']\s+(?:property|name)=["\']'
            + re.escape(name)
            + r'["\']'
        )
        match = re.search(pattern, raw_html, flags=re.I | re.S)
        if match:
            return html.unescape(match.group(1).strip())
    return ""


def extract_first_tag(raw_html: str, tag: str) -> str:
    match = re.search(rf"<{tag}\b[^>]*>(.*?)</{tag}>", raw_html, flags=re.I | re.S)
    return match.group(1) if match else ""


def extract_article_links(raw_html: str, page_url: str, category_url: str) -> tuple[set[str], set[str]]:
    article_urls: set[str] = set()
    page_urls: set[str] = set()
    category_path = urllib.parse.urlparse(category_url).path.rstrip("/")

    for match in re.finditer(r'<a\b[^>]*href=["\'](.*?)["\'][^>]*>(.*?)</a>', raw_html, flags=re.I | re.S):
        url = absolute_url(match.group(1), page_url)
        if not url:
            continue
        parsed = urllib.parse.urlparse(url)
        host = parsed.netloc.lower()
        path = parsed.path.rstrip("/")
        text = clean_text(match.group(2)).lower()

        is_canonical_story = (
            host in {"adventistmission.org", "www.adventistmission.org"}
            and path.startswith(category_path + "/")
            and path != category_path
        )
        is_classic_story = host == "am.adventistmission.org" and re.match(r"^/[ac]\d+$", path)

        if is_canonical_story or is_classic_story:
            article_urls.add(urllib.parse.urlunparse(parsed._replace(fragment="")))
            continue

        if path == category_path and (
            "next" in text or "older" in text or parsed.query or "page" in url.lower()
        ):
            page_urls.add(urllib.parse.urlunparse(parsed._replace(fragment="")))

    return article_urls, page_urls


def extract_body(raw_html: str) -> str:
    for tag in ("article", "main"):
        body = extract_first_tag(raw_html, tag)
        if body:
            break
    else:
        body = extract_first_tag(raw_html, "body") or raw_html

    body = re.sub(r"<(nav|footer|header|form|script|style|svg)\b.*?</\1>", " ", body, flags=re.I | re.S)
    body = re.sub(
        r'<[^>]+(?:class|id)=["\'][^"\']*(share|newsletter|menu|footer|nav|breadcrumb|social)[^"\']*["\'][^>]*>.*?</[^>]+>',
        " ",
        body,
        flags=re.I | re.S,
    )
    return body


def markdown_from_html(body: str, base_url: str) -> str:
    body = re.sub(r"\r\n?", "\n", body)

    def image_repl(match: re.Match[str]) -> str:
        attrs = match.group(1)
        src_match = re.search(r'src=["\'](.*?)["\']', attrs, flags=re.I | re.S)
        if not src_match:
            return "\n\n"
        alt_match = re.search(r'alt=["\'](.*?)["\']', attrs, flags=re.I | re.S)
        src = absolute_url(src_match.group(1), base_url)
        alt = clean_text(alt_match.group(1)) if alt_match else ""
        return f"\n\n![{alt}]({src})\n\n"

    body = re.sub(r"<img\b([^>]*)>", image_repl, body, flags=re.I | re.S)
    for level in range(1, 5):
        body = re.sub(
            rf"<h{level}\b[^>]*>(.*?)</h{level}>",
            lambda m, level=level: "\n\n" + ("#" * min(level, 2)) + " " + clean_text(m.group(1)) + "\n\n",
            body,
            flags=re.I | re.S,
        )
    body = re.sub(
        r"<blockquote\b[^>]*>(.*?)</blockquote>",
        lambda m: "\n\n> " + clean_text(m.group(1)) + "\n\n",
        body,
        flags=re.I | re.S,
    )
    body = re.sub(
        r"<li\b[^>]*>(.*?)</li>",
        lambda m: "\n- " + clean_text(m.group(1)),
        body,
        flags=re.I | re.S,
    )
    body = re.sub(
        r"<p\b[^>]*>(.*?)</p>",
        lambda m: "\n\n" + clean_text(m.group(1)) + "\n\n",
        body,
        flags=re.I | re.S,
    )
    body = re.sub(r"<br\s*/?>", "\n", body, flags=re.I)
    body = re.sub(r"<[^>]+>", " ", body)
    body = html.unescape(body)
    lines = [re.sub(r"[ \t]+", " ", line).strip() for line in body.splitlines()]
    compact: list[str] = []
    blank = False
    for line in lines:
        if not line:
            if not blank:
                compact.append("")
            blank = True
            continue
        compact.append(line)
        blank = False
    return "\n".join(compact).strip()


def fetch_article(url: str, category: str, log: Log) -> Story | None:
    try:
        raw_html = http_get(url).decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"skip fetch failed: {url} ({exc})")
        return None
    if is_security_checkpoint(raw_html):
        log.write(f"skip blocked by security checkpoint: {url}")
        return None

    title = extract_meta(raw_html, "og:title", "twitter:title")
    if not title:
        title = clean_text(extract_first_tag(raw_html, "h1"))
    title = re.sub(r"\s+\|\s+Adventist Mission.*$", "", title).strip()

    date_value = extract_meta(raw_html, "article:published_time", "date", "pubdate")
    if not date_value:
        time_match = re.search(r"<time\b[^>]*(?:datetime=['\"](.*?)['\"])?[^>]*>(.*?)</time>", raw_html, flags=re.I | re.S)
        if time_match:
            date_value = time_match.group(1) or clean_text(time_match.group(2))
    if not date_value:
        date_value = clean_text(raw_html[:12000])
    story_date = parse_date(date_value)
    if story_date is None:
        story_date = parse_sabbath_story_date(raw_html, url)
    if story_date is None:
        log.write(f"skip undated article: {url}")
        return None

    body = extract_body(raw_html)
    markdown = markdown_from_html(body, url)
    if not title or len(markdown) < 80:
        log.write(f"skip thin article: {url}")
        return None

    hero = extract_meta(raw_html, "og:image", "twitter:image")
    if not hero:
        image_match = re.search(r'<img\b[^>]*src=["\'](.*?)["\']', body, flags=re.I | re.S)
        hero = absolute_url(image_match.group(1), url) if image_match else ""

    return Story(
        year=story_date.year,
        quarter=quarter_for_date(story_date),
        category=category,
        title=title,
        date=story_date,
        slug=slug_from_url(url),
        source_url=url,
        markdown=markdown,
        hero_image_url=hero,
        original_html_backup=body.strip(),
        created_at=dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        updated_at=dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
    )


def crawl_listing(category: str, start_url: str, log: Log, max_pages: int) -> set[str]:
    seen_pages: set[str] = set()
    pending = [start_url]
    article_urls: set[str] = set()

    while pending and len(seen_pages) < max_pages:
        page_url = pending.pop(0)
        if page_url in seen_pages:
            continue
        seen_pages.add(page_url)
        try:
            raw = http_get(page_url).decode("utf-8", errors="replace")
        except (urllib.error.URLError, TimeoutError) as exc:
            log.write(f"listing fetch failed: {category} {page_url} ({exc})")
            continue
        if is_security_checkpoint(raw):
            log.write(f"listing blocked by security checkpoint: {category} {page_url}")
            continue

        articles, pages = extract_article_links(raw, page_url, start_url)
        article_urls.update(articles)
        for page in sorted(pages):
            if page not in seen_pages and page not in pending:
                pending.append(page)

    log.write(f"{category}: found {len(article_urls)} article links across {len(seen_pages)} listing page(s)")
    return article_urls


def load_manual_covers(path: Path) -> dict[str, str]:
    if not path.exists():
        return {}
    covers: dict[str, str] = {}
    current_id = ""
    current_url = ""
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.strip()
        if line.startswith("- "):
            if current_id and current_url:
                covers[current_id] = current_url
            current_id = ""
            current_url = ""
            line = line[2:].strip()
        if ":" not in line:
            continue
        key, value = line.split(":", 1)
        value = value.strip().strip('"').strip("'")
        if key.strip() == "id":
            current_id = value
        elif key.strip() == "coverImageUrl":
            current_url = value
    if current_id and current_url:
        covers[current_id] = current_url
    return covers


def yaml_value(value: object) -> str:
    if value is None:
        return ""
    if isinstance(value, int):
        return str(value)
    text = str(value)
    if text == "":
        return ""
    return json.dumps(text, ensure_ascii=False)


def display_path(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def image_extension(url: str) -> str:
    path = urllib.parse.urlparse(url).path.lower()
    for ext in (".jpg", ".jpeg", ".png", ".webp"):
        if path.endswith(ext):
            return ".jpg" if ext == ".jpeg" else ext
    return ".jpg"


def download_image(url: str, path: Path, log: Log) -> bool:
    if not url:
        return False
    try:
        data = http_get(url, timeout=45)
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"image download failed: {url} ({exc})")
        return False
    if len(data) < 1024:
        log.write(f"image download too small: {url}")
        return False
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    return True


def _quarter_from_ordinal(value: str) -> int:
    return {
        "1st": 1,
        "first": 1,
        "2nd": 2,
        "second": 2,
        "3rd": 3,
        "third": 3,
        "4th": 4,
        "fourth": 4,
    }.get(value.strip().lower(), 0)


def _quarter_ordinal(quarter: int) -> str:
    return {1: "1st", 2: "2nd", 3: "3rd", 4: "4th"}[quarter]


def _normalize_sdrc_cover_year(url: str, year: int, quarter: int) -> str:
    return re.sub(
        rf"MS{quarter}Q-\d{{4}}\.jpg$",
        f"MS{quarter}Q-{year}.jpg",
        url,
        flags=re.I,
    )


def _merge_assets(
    target: dict[tuple[int, int, str], QuarterAssets],
    key: tuple[int, int, str],
    incoming: QuarterAssets,
) -> None:
    current = target.setdefault(key, QuarterAssets())
    if incoming.source_url and not current.source_url:
        current.source_url = incoming.source_url
    if incoming.cover_url and not current.cover_url:
        current.cover_url = incoming.cover_url
    if incoming.original_pdf_url and not current.original_pdf_url:
        current.original_pdf_url = incoming.original_pdf_url


def fetch_sdrc_children_archive(
    log: Log,
    *,
    verify_pdfs: bool,
) -> tuple[list[Story], dict[tuple[int, int, str], QuarterAssets]]:
    try:
        raw_html = http_get(SDRC_CHILDREN_ARCHIVE_URL).decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"SDRC children archive fetch failed: {exc}")
        return [], {}

    raw_html = strip_html_comments(raw_html)
    stories: list[Story] = []
    assets: dict[tuple[int, int, str], QuarterAssets] = {}
    now = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")

    section_re = re.compile(
        r'<a\b[^>]*href=["\'](?P<pdf>[^"\']*mcq-(?P<ord>1st|2nd|3rd|4th)-quarter-(?P<year>20\d{2})\.pdf)["\'][^>]*>\s*'
        r'<img\b(?P<imgattrs>[^>]*)>.*?</a>.*?'
        r"<h4\b[^>]*>.*?(?P<heading_q>[1-4])Q\s+(?P=year).*?</h4>\s*"
        r"<table\b[^>]*>(?P<table>.*?)</table>",
        flags=re.I | re.S,
    )
    story_re = re.compile(
        r'<a\b[^>]*href=["\'](?P<href>[^"\']*CMS_(?P<quarter>[1-4])QWK(?P<week>\d{1,2})\.pdf)["\'][^>]*>'
        r"(?P<title>.*?)</a>",
        flags=re.I | re.S,
    )

    for section in section_re.finditer(raw_html):
        year = int(section.group("year"))
        quarter = int(section.group("heading_q"))
        if quarter != _quarter_from_ordinal(section.group("ord")):
            log.write(f"SDRC children quarter mismatch skipped: {year} {section.group('ord')}")
            continue

        imgattrs = section.group("imgattrs")
        cover_match = re.search(r'src=["\'](.*?)["\']', imgattrs, flags=re.I | re.S)
        original_pdf = absolute_url(section.group("pdf"), SDRC_CHILDREN_ARCHIVE_URL)
        if original_pdf and verify_pdfs and not remote_pdf_available(original_pdf, log):
            original_pdf = ""
        cover_url = absolute_url(cover_match.group(1), SDRC_CHILDREN_ARCHIVE_URL) if cover_match else ""
        if cover_url:
            cover_url = _normalize_sdrc_cover_year(cover_url, year, quarter)
        key = quarter_key(year, quarter, "children")
        _merge_assets(
            assets,
            key,
            QuarterAssets(
                source_url=SDRC_CHILDREN_ARCHIVE_URL,
                cover_url=cover_url,
                original_pdf_url=original_pdf,
            ),
        )

        seen_weeks: set[int] = set()
        for item in story_re.finditer(section.group("table")):
            link_quarter = int(item.group("quarter"))
            week = int(item.group("week"))
            if link_quarter != quarter or week < 1 or week > 13 or week in seen_weeks:
                continue
            seen_weeks.add(week)

            pdf_url = absolute_url(item.group("href"), SDRC_CHILDREN_ARCHIVE_URL)
            if verify_pdfs and not remote_pdf_available(pdf_url, log):
                continue
            title = clean_text(item.group("title")) or f"Week {week}"
            story_date = sabbath_date_for_week(year, quarter, week)
            stories.append(
                Story(
                    year=year,
                    quarter=quarter,
                    category="children",
                    title=title,
                    date=story_date,
                    slug=f"sdrc-children-{year}-q{quarter}-week-{week:02d}",
                    source_url=SDRC_CHILDREN_ARCHIVE_URL,
                    markdown="",
                    pdf_url=pdf_url,
                    week=week,
                    created_at=now,
                    updated_at=now,
                )
            )

        log.write(f"SDRC children: {year} Q{quarter} found {len(seen_weeks)} weekly PDF story link(s)")

    return stories, assets


def fetch_sdrc_adult_archive(
    log: Log,
    *,
    verify_pdfs: bool,
) -> tuple[list[Story], dict[tuple[int, int, str], QuarterAssets]]:
    try:
        raw_html = http_get(SDRC_ADULT_ARCHIVE_URL).decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"SDRC adult/youth archive fetch failed: {exc}")
        return [], {}

    raw_html = strip_html_comments(raw_html)
    stories: list[Story] = []
    assets: dict[tuple[int, int, str], QuarterAssets] = {}
    now = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")

    section_re = re.compile(
        r'<a\b[^>]*href=["\'](?P<pdf>[^"\']*mqa-(?P<ord>1st|2nd|3rd|4th)-quarter-(?P<year>20\d{2})\.pdf)["\'][^>]*>\s*'
        r'<img\b(?P<imgattrs>[^>]*)>.*?</a>.*?'
        r"<h4\b[^>]*>.*?Adults/Youth\s+Mission\s+Story\s+Weekly\s+(?P<heading_q>[1-4])Q\s+(?P=year).*?</h4>\s*"
        r"<table\b[^>]*>(?P<table>.*?)</table>",
        flags=re.I | re.S,
    )
    story_re = re.compile(
        r'<a\b[^>]*href=["\'](?P<href>[^"\']*AMS_(?P<quarter>[1-4])QWK(?P<week>\d{1,2})\.pdf)["\'][^>]*>'
        r"(?P<title>.*?)</a>",
        flags=re.I | re.S,
    )

    for section in section_re.finditer(raw_html):
        year = int(section.group("year"))
        quarter = int(section.group("heading_q"))
        if quarter != _quarter_from_ordinal(section.group("ord")):
            log.write(f"SDRC adult/youth quarter mismatch skipped: {year} {section.group('ord')}")
            continue

        imgattrs = section.group("imgattrs")
        cover_match = re.search(r'src=["\'](.*?)["\']', imgattrs, flags=re.I | re.S)
        original_pdf = absolute_url(section.group("pdf"), SDRC_ADULT_ARCHIVE_URL)
        if original_pdf and verify_pdfs and not remote_pdf_available(original_pdf, log):
            original_pdf = ""
        cover_url = absolute_url(cover_match.group(1), SDRC_ADULT_ARCHIVE_URL) if cover_match else ""
        if cover_url:
            cover_url = _normalize_sdrc_cover_year(cover_url, year, quarter)
        key = quarter_key(year, quarter, "youth_adult")
        _merge_assets(
            assets,
            key,
            QuarterAssets(
                source_url=SDRC_ADULT_ARCHIVE_URL,
                cover_url=cover_url,
                original_pdf_url=original_pdf,
            ),
        )

        seen_weeks: set[int] = set()
        for item in story_re.finditer(section.group("table")):
            link_quarter = int(item.group("quarter"))
            week = int(item.group("week"))
            if link_quarter != quarter or week < 1 or week > 13 or week in seen_weeks:
                continue
            seen_weeks.add(week)

            pdf_url = absolute_url(item.group("href"), SDRC_ADULT_ARCHIVE_URL)
            if verify_pdfs and not remote_pdf_available(pdf_url, log):
                continue
            title = clean_text(item.group("title")) or f"Week {week}"
            story_date = sabbath_date_for_week(year, quarter, week)
            stories.append(
                Story(
                    year=year,
                    quarter=quarter,
                    category="youth_adult",
                    title=title,
                    date=story_date,
                    slug=f"sdrc-youth-adult-{year}-q{quarter}-week-{week:02d}",
                    source_url=SDRC_ADULT_ARCHIVE_URL,
                    markdown="",
                    pdf_url=pdf_url,
                    week=week,
                    created_at=now,
                    updated_at=now,
                )
            )

        log.write(f"SDRC adult/youth: {year} Q{quarter} found {len(seen_weeks)} weekly PDF story link(s)")

    return stories, assets


def fetch_sdrc_adult_pdf_assets(
    log: Log,
    *,
    verify_pdfs: bool,
) -> dict[tuple[int, int, str], QuarterAssets]:
    try:
        raw_html = http_get(SDRC_MISSION_SLIDES_URL).decode("utf-8", errors="replace")
    except (urllib.error.URLError, TimeoutError) as exc:
        log.write(f"SDRC mission slides fetch failed: {exc}")
        return {}

    raw_html = strip_html_comments(raw_html)
    assets: dict[tuple[int, int, str], QuarterAssets] = {}
    cover_re = re.compile(
        r'<img\b[^>]*src=["\'](?P<cover>[^"\']*mission_covers/MS(?P<quarter>[1-4])Q-(?P<year>20\d{2})\.jpg)["\']',
        flags=re.I | re.S,
    )
    covers = list(cover_re.finditer(raw_html))

    for index, cover in enumerate(covers):
        quarter = int(cover.group("quarter"))
        year = int(cover.group("year"))
        start = cover.end()
        end = covers[index + 1].start() if index + 1 < len(covers) else len(raw_html)
        section = raw_html[start:end]
        ordinal = _quarter_ordinal(quarter)
        pdf_match = re.search(
            rf'<a\b[^>]*href=["\'](?P<pdf>[^"\']*mqa-{ordinal}-quarter-{year}\.pdf)["\']',
            section,
            flags=re.I | re.S,
        )
        if not pdf_match:
            continue
        original_pdf = absolute_url(pdf_match.group("pdf"), SDRC_MISSION_SLIDES_URL)
        if verify_pdfs and not remote_pdf_available(original_pdf, log):
            continue

        key = quarter_key(year, quarter, "youth_adult")
        _merge_assets(
            assets,
            key,
            QuarterAssets(
                source_url=SDRC_MISSION_SLIDES_URL,
                cover_url=absolute_url(cover.group("cover"), SDRC_MISSION_SLIDES_URL),
                original_pdf_url=original_pdf,
            ),
        )
        log.write(f"SDRC adult/youth: {year} Q{quarter} found quarterly PDF")

    return assets


def write_quarter(
    output_root: Path,
    year: int,
    quarter: int,
    category: str,
    stories: list[Story],
    manual_cover_url: str,
    assets: QuarterAssets,
    download_images: bool,
    log: Log,
) -> None:
    q_dir = output_root / str(year) / f"Q{quarter}" / ("youth_adult" if category == "youth_adult" else "children")
    images_dir = q_dir / "images"
    q_dir.mkdir(parents=True, exist_ok=True)
    images_dir.mkdir(exist_ok=True)

    for old in q_dir.glob("week-*.md"):
        old.unlink()
    for old in images_dir.glob("week-*.*"):
        old.unlink()

    stories = sorted(stories, key=lambda item: (item.date, item.slug))
    deduped: dict[str, Story] = {}
    for story in stories:
        dedupe_key = story.pdf_url or story.source_url or story.slug
        deduped[dedupe_key] = story
    stories = list(deduped.values())

    if len(stories) > 13:
        log.write(f"warning: {year} Q{quarter} {category} has {len(stories)} stories; keeping first 13")
        stories = stories[:13]
    elif stories and len(stories) != 13:
        log.write(f"warning: {year} Q{quarter} {category} has {len(stories)} story/stories")

    cover_url = manual_cover_url or assets.cover_url or next((s.hero_image_url for s in stories if s.hero_image_url), "")
    cover_file = ""
    if cover_url and download_images:
        cover_path = q_dir / f"cover{image_extension(cover_url)}"
        if download_image(cover_url, cover_path, log):
            cover_file = cover_path.name

    for index, story in enumerate(stories, start=1):
        story.week = index
        hero_file = ""
        if story.hero_image_url and download_images:
            hero_path = images_dir / f"week-{index:02d}{image_extension(story.hero_image_url)}"
            if download_image(story.hero_image_url, hero_path, log):
                hero_file = f"images/{hero_path.name}"
        story.local_hero_image = hero_file
        if story.markdown.strip():
            md_path = q_dir / f"week-{index:02d}.md"
            md_path.write_text(markdown_file(story), encoding="utf-8")

    q_path = q_dir / "quarter.yml"
    q_path.write_text(
        quarter_yaml(
            year=year,
            quarter=quarter,
            category=category,
            status="published",
            stories=stories,
            cover_file=cover_file,
            cover_url=cover_url,
            source_url=assets.source_url or CATEGORIES[category],
            original_pdf_url=assets.original_pdf_url,
        ),
        encoding="utf-8",
    )
    log.write(f"wrote {display_path(q_path)}")


def markdown_file(story: Story) -> str:
    hero = story.local_hero_image
    lines = [
        "---",
        f"id: {yaml_value(story.id)}",
        f"year: {story.year}",
        f"quarter: Q{story.quarter}",
        f"category: {story.category}",
        f"week: {story.week}",
        f"title: {yaml_value(story.title)}",
        f"date: {story.date.isoformat()}",
        f"slug: {yaml_value(story.slug)}",
        f"sourceUrl: {yaml_value(story.source_url)}",
        f"heroImage: {yaml_value(hero)}",
        f"heroImageUrl: {yaml_value(story.hero_image_url)}",
        f"createdAt: {yaml_value(story.created_at)}",
        f"updatedAt: {yaml_value(story.updated_at)}",
        "---",
        "",
        f"# {story.title}",
        "",
        story.markdown.strip(),
        "",
    ]
    return "\n".join(lines)


def quarter_yaml(
    *,
    year: int,
    quarter: int,
    category: str,
    status: str,
    stories: list[Story],
    cover_file: str,
    cover_url: str,
    source_url: str,
    original_pdf_url: str,
) -> str:
    qid = quarter_id(year, quarter, category)
    label = "Children’s" if category == "children" else "Youth & Adult"
    lines = [
        f"id: {qid}",
        f"year: {year}",
        f"quarter: Q{quarter}",
        f"category: {category}",
        f"status: {status}",
        f"title: {yaml_value(f'{label} Mission Quarterly {year} Q{quarter}')}",
        f"cover: {yaml_value(cover_file)}",
        f"coverImageUrl: {yaml_value(cover_url)}",
        f"sourceUrl: {yaml_value(source_url)}",
        f"originalPdfUrl: {yaml_value(original_pdf_url)}",
        "originalPdfLocalPath:",
    ]
    if not stories:
        lines.append("stories: []")
        return "\n".join(lines) + "\n"

    lines.append("stories:")
    for story in stories:
        lines.extend(
            [
                f"  - week: {story.week}",
                f"    id: {yaml_value(story.id)}",
                f"    title: {yaml_value(story.title)}",
                f"    date: {story.date.isoformat()}",
                f"    slug: {yaml_value(story.slug)}",
                f"    file: {yaml_value(f'week-{story.week:02d}.md' if story.markdown.strip() else '')}",
                f"    sourceUrl: {yaml_value(story.source_url)}",
                f"    pdfUrl: {yaml_value(story.pdf_url)}",
                f"    localPdfPath: {yaml_value(story.local_pdf_path)}",
                f"    heroImage: {yaml_value(story.local_hero_image)}",
                f"    heroImageUrl: {yaml_value(story.hero_image_url)}",
                f"    createdAt: {yaml_value(story.created_at)}",
                f"    updatedAt: {yaml_value(story.updated_at)}",
            ]
        )
    return "\n".join(lines) + "\n"


def write_pending(output_root: Path, spec: str, log: Log) -> None:
    match = re.match(r"^(\d{4})-Q([1-4]):(children|youth_adult|youth-adult)$", spec)
    if not match:
        raise SystemExit(f"Invalid --create-pending value: {spec}")
    year = int(match.group(1))
    quarter = int(match.group(2))
    category = match.group(3).replace("-", "_")
    q_dir = output_root / str(year) / f"Q{quarter}" / category
    q_dir.mkdir(parents=True, exist_ok=True)
    q_path = q_dir / "quarter.yml"
    if q_path.exists() and "stories:\n  -" in q_path.read_text(encoding="utf-8"):
        log.write(f"skip pending placeholder because stories exist: {display_path(q_path)}")
        return
    q_path.write_text(
        quarter_yaml(
            year=year,
            quarter=quarter,
            category=category,
            status="pending",
            stories=[],
            cover_file="",
            cover_url="",
            source_url=CATEGORIES[category],
            original_pdf_url="",
        ),
        encoding="utf-8",
    )
    log.write(f"wrote pending placeholder {display_path(q_path)}")


def issue_manifest(
    year: int,
    quarter: int,
    category: str,
    stories: list[Story],
    manual_cover_url: str,
    assets: QuarterAssets,
) -> dict[str, object]:
    stories = sorted(stories, key=lambda item: item.week)
    label = "Children’s" if category == "children" else "Youth & Adult"
    cover_url = manual_cover_url or assets.cover_url or next((s.hero_image_url for s in stories if s.hero_image_url), "")
    return {
        "id": quarter_id(year, quarter, category),
        "status": "published",
        "title": f"{label} Mission Quarterly {year} Q{quarter}",
        "year": year,
        "quarter": quarter,
        "humanDate": f"Q{quarter} {year}",
        "sourceUrl": assets.source_url or CATEGORIES[category],
        "coverUrl": cover_url,
        "originalPdfUrl": assets.original_pdf_url,
        "originalPdfLocalPath": "",
        "stories": [
            {
                "id": story.id,
                "year": story.year,
                "quarter": story.quarter,
                "category": story.category,
                "weekNumber": story.week,
                "title": story.title,
                "date": story.date.isoformat(),
                "slug": story.slug,
                "sourceUrl": story.source_url,
                "filePath": "",
                "pdfUrl": story.pdf_url,
                "localPdfPath": story.local_pdf_path,
                "heroImageUrl": story.hero_image_url,
                "localHeroImagePath": story.local_hero_image,
                "markdownContent": story.markdown.strip(),
                "originalHtmlBackup": story.original_html_backup,
                "createdAt": story.created_at,
                "updatedAt": story.updated_at,
            }
            for story in stories
        ],
    }


def write_library_manifest(
    output_root: Path,
    grouped: dict[tuple[int, int, str], list[Story]],
    quarter_assets: dict[tuple[int, int, str], QuarterAssets],
    covers: dict[str, str],
    log: Log,
) -> None:
    payload: dict[str, object] = {
        "schemaVersion": 1,
        "updatedAt": dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds"),
        "adultYouth": [],
        "children": [],
    }

    keys = set(grouped.keys()) | set(quarter_assets.keys())
    for year, quarter, category in sorted(keys):
        stories = grouped.get((year, quarter, category), [])
        assets = quarter_assets.get((year, quarter, category), QuarterAssets())
        if not stories and not assets.original_pdf_url:
            continue
        issue = issue_manifest(
            year,
            quarter,
            category,
            stories,
            manual_cover_url=covers.get(quarter_id(year, quarter, category), ""),
            assets=assets,
        )
        key = "children" if category == "children" else "adultYouth"
        payload[key].append(issue)  # type: ignore[index, union-attr]

    path = output_root / "library.json"
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    log.write(f"wrote {display_path(path)}")


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--cover-config", type=Path, default=DEFAULT_COVER_CONFIG)
    parser.add_argument("--log-file", type=Path, default=DEFAULT_LOG)
    parser.add_argument("--from-year", type=int, default=2025)
    parser.add_argument("--max-pages", type=int, default=20)
    parser.add_argument("--no-download-images", action="store_true")
    parser.add_argument(
        "--source",
        choices=("sdrc", "adventist", "all"),
        default="sdrc",
        help="Select the ingestion source. SDRC is the default backup source while Adventist Mission blocks app/server scraping.",
    )
    parser.add_argument(
        "--skip-pdf-check",
        action="store_true",
        help="Do not verify discovered PDF links before writing them.",
    )
    parser.add_argument(
        "--insecure",
        action="store_true",
        help="Disable TLS verification for local environments with broken CA stores.",
    )
    parser.add_argument(
        "--create-pending",
        action="append",
        default=[],
        help="Create a pending placeholder, e.g. 2026-Q4:children.",
    )
    args = parser.parse_args(argv)

    global SSL_CONTEXT
    if args.insecure:
        SSL_CONTEXT = ssl._create_unverified_context()

    log = Log()
    today = dt.date.today()
    current_key = today.year * 10 + quarter_for_date(today)
    covers = load_manual_covers(args.cover_config)
    grouped: dict[tuple[int, int, str], list[Story]] = {}
    quarter_assets: dict[tuple[int, int, str], QuarterAssets] = {}

    def include_quarter(year: int, quarter: int) -> bool:
        return year >= args.from_year and (year * 10 + quarter) <= current_key

    if args.source in {"adventist", "all"}:
        for category, listing_url in CATEGORIES.items():
            article_urls = crawl_listing(category, listing_url, log, args.max_pages)
            for url in sorted(article_urls):
                story = fetch_article(url, category, log)
                if story is None:
                    continue
                story_key = story.year * 10 + story.quarter
                if story.year < args.from_year or story_key > current_key:
                    log.write(f"skip outside requested/current range: {url}")
                    continue
                if story.date.weekday() != 5:
                    log.write(f"warning: story date is not a Sabbath: {story.date} {url}")
                grouped.setdefault(quarter_key(story.year, story.quarter, category), []).append(story)

    if args.source in {"sdrc", "all"}:
        sdrc_children, sdrc_children_assets = fetch_sdrc_children_archive(
            log,
            verify_pdfs=not args.skip_pdf_check,
        )
        for key, asset in sdrc_children_assets.items():
            if include_quarter(key[0], key[1]):
                _merge_assets(quarter_assets, key, asset)
        for story in sdrc_children:
            if not include_quarter(story.year, story.quarter):
                continue
            grouped.setdefault(quarter_key(story.year, story.quarter, "children"), []).append(story)

        sdrc_adult_stories, sdrc_adult_archive_assets = fetch_sdrc_adult_archive(
            log,
            verify_pdfs=not args.skip_pdf_check,
        )
        for key, asset in sdrc_adult_archive_assets.items():
            if include_quarter(key[0], key[1]):
                _merge_assets(quarter_assets, key, asset)
        for story in sdrc_adult_stories:
            if not include_quarter(story.year, story.quarter):
                continue
            grouped.setdefault(quarter_key(story.year, story.quarter, "youth_adult"), []).append(story)

        sdrc_adult_assets = fetch_sdrc_adult_pdf_assets(
            log,
            verify_pdfs=not args.skip_pdf_check,
        )
        for key, asset in sdrc_adult_assets.items():
            if include_quarter(key[0], key[1]):
                _merge_assets(quarter_assets, key, asset)

    args.output.mkdir(parents=True, exist_ok=True)
    keys_to_write = {
        key
        for key in (set(grouped.keys()) | set(quarter_assets.keys()))
        if grouped.get(key) or quarter_assets.get(key, QuarterAssets()).original_pdf_url
    }
    for year, quarter, category in sorted(keys_to_write):
        write_quarter(
            args.output,
            year,
            quarter,
            category,
            grouped.get((year, quarter, category), []),
            manual_cover_url=covers.get(quarter_id(year, quarter, category), ""),
            assets=quarter_assets.get((year, quarter, category), QuarterAssets()),
            download_images=not args.no_download_images,
            log=log,
        )

    for pending in args.create_pending:
        write_pending(args.output, pending, log)

    write_library_manifest(args.output, grouped, quarter_assets, covers, log)

    log.save(args.log_file)
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
