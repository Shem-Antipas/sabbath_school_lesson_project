#!/usr/bin/env python3
"""Validate generated Mission Quarterly bundled content."""

from __future__ import annotations

import argparse
import datetime as dt
import json
import re
import sys
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_CONTENT = ROOT / "sda_lesson_app" / "assets" / "content" / "mission_quarterly"


def display_path(path: Path) -> str:
    try:
        return str(path.relative_to(ROOT))
    except ValueError:
        return str(path)


def parse_scalar(value: str) -> str:
    value = value.strip()
    if not value or value == "null":
        return ""
    if value.startswith('"') and value.endswith('"'):
        try:
            return str(json.loads(value))
        except json.JSONDecodeError:
            return value[1:-1]
    if value.startswith("'") and value.endswith("'"):
        return value[1:-1]
    return value


def split_entry(line: str) -> tuple[str, str]:
    if ":" not in line:
        return "", ""
    key, value = line.split(":", 1)
    return key.strip(), parse_scalar(value)


def parse_quarter(path: Path) -> dict[str, object]:
    out: dict[str, object] = {}
    stories: list[dict[str, str]] = []
    current: dict[str, str] | None = None
    in_stories = False

    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.rstrip()
        trimmed = line.strip()
        if not trimmed or trimmed.startswith("#"):
            continue
        if trimmed == "stories:":
            in_stories = True
            out["stories"] = stories
            continue
        if in_stories:
            if trimmed.startswith("- "):
                current = {}
                stories.append(current)
                rest = trimmed[2:].strip()
                key, value = split_entry(rest)
                if key:
                    current[key] = value
                continue
            if line.startswith(" ") and current is not None:
                key, value = split_entry(trimmed)
                if key:
                    current[key] = value
                continue
            in_stories = False
        key, value = split_entry(trimmed)
        if key:
            out[key] = value

    out["stories"] = stories
    return out


def validate(content_root: Path) -> int:
    errors: list[str] = []
    warnings: list[str] = []

    quarter_files = sorted(content_root.glob("**/quarter.yml"))
    if not quarter_files:
        warnings.append(f"No quarter.yml files found under {content_root}")

    for quarter_file in quarter_files:
        data = parse_quarter(quarter_file)
        rel = display_path(quarter_file)
        status = str(data.get("status") or "published")
        stories = data.get("stories")
        if not isinstance(stories, list):
            errors.append(f"{rel}: stories must be a list")
            continue

        cover = str(data.get("cover") or "")
        cover_url = str(data.get("coverImageUrl") or "")
        if cover and not (quarter_file.parent / cover).exists():
            warnings.append(f"{rel}: cover file missing: {cover}")
        if not cover and not cover_url:
            warnings.append(f"{rel}: no cover configured")

        if status == "pending":
            if stories:
                errors.append(f"{rel}: pending quarter must have stories: []")
            continue

        original_pdf = str(data.get("originalPdfUrl") or data.get("originalPdfLocalPath") or "")
        if len(stories) != 13 and not (len(stories) == 0 and original_pdf):
            warnings.append(f"{rel}: expected 13 stories, found {len(stories)}")

        seen_weeks: set[int] = set()
        dates: list[dt.date] = []
        for item in stories:
            if not isinstance(item, dict):
                errors.append(f"{rel}: malformed story row")
                continue
            week = int(str(item.get("week") or "0") or "0")
            if week < 1 or week > 13:
                errors.append(f"{rel}: invalid week number {week}")
            if week in seen_weeks:
                errors.append(f"{rel}: duplicate week {week}")
            seen_weeks.add(week)

            for required in ("title", "date", "sourceUrl"):
                if not str(item.get(required) or "").strip():
                    errors.append(f"{rel}: week {week} missing {required}")

            file_name = str(item.get("file") or "")
            pdf_url = str(item.get("pdfUrl") or item.get("localPdfPath") or "")
            if not file_name and not pdf_url:
                errors.append(f"{rel}: week {week} missing file or pdfUrl")
            elif file_name:
                story_path = quarter_file.parent / file_name
                if not story_path.exists():
                    errors.append(f"{rel}: week {week} file missing: {file_name}")
                    continue
                body = story_path.read_text(encoding="utf-8")
                markdown_body = re.sub(r"^---.*?---", "", body, flags=re.S).strip()
                if len(markdown_body) < 80:
                    errors.append(f"{rel}: week {week} markdown content is too short")

            try:
                dates.append(dt.date.fromisoformat(str(item.get("date"))))
            except ValueError:
                errors.append(f"{rel}: week {week} invalid date {item.get('date')}")

        if dates != sorted(dates):
            errors.append(f"{rel}: story dates are not ascending")

    for warning in warnings:
        print(f"WARNING: {warning}")
    for error in errors:
        print(f"ERROR: {error}")
    return 1 if errors else 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--content-root", type=Path, default=DEFAULT_CONTENT)
    args = parser.parse_args(argv)
    return validate(args.content_root)


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
