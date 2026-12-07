#!/usr/bin/env python3
"""Validate and package the standalone Phase 5 WoW compatibility diagnostic."""

from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path, PurePosixPath


ROOT = Path(__file__).resolve().parents[1]
DIAGNOSTICS_DIR = ROOT / "tools" / "ForeverAnnouncersPhase5"
TOC_PATH = DIAGNOSTICS_DIR / "ForeverAnnouncersPhase5.toc"
REQUIRED_METADATA = ("Interface", "Title", "Version")
EXPECTED_INTERFACE = "16001"
README_NAME = "README.md"


class ValidationError(Exception):
    """Raised when the companion addon's manifest or package is invalid."""


def parse_manifest() -> tuple[dict[str, str], list[str]]:
    metadata: dict[str, str] = {}
    files: list[str] = []

    try:
        lines = TOC_PATH.read_text(encoding="utf-8-sig").splitlines()
    except OSError as exc:
        raise ValidationError(f"Cannot read diagnostics TOC: {exc}") from exc

    for line_number, raw_line in enumerate(lines, start=1):
        line = raw_line.strip()
        if not line:
            continue
        if line.startswith("##"):
            key, separator, value = line[2:].partition(":")
            if not separator or not key.strip():
                raise ValidationError(f"Malformed TOC metadata on line {line_number}")
            key = key.strip()
            if key in metadata:
                raise ValidationError(f"Duplicate TOC metadata key: {key}")
            metadata[key] = value.strip()
        elif not line.startswith("#"):
            normalized = line.replace("\\", "/")
            candidate = PurePosixPath(normalized)
            if candidate.is_absolute() or ".." in candidate.parts:
                raise ValidationError(f"Unsafe TOC entry: {line}")
            files.append(normalized.removeprefix("./"))

    missing = [key for key in REQUIRED_METADATA if not metadata.get(key)]
    if missing:
        raise ValidationError("Missing TOC metadata: " + ", ".join(missing))
    if metadata["Interface"] != EXPECTED_INTERFACE:
        raise ValidationError(
            f"Expected Interface {EXPECTED_INTERFACE}, got {metadata['Interface']!r}"
        )
    if not re.fullmatch(r"\d+(?:\s*,\s*\d+)*", metadata["Interface"]):
        raise ValidationError("Invalid Interface metadata")
    if files != ["Phase5Diagnostics.lua"]:
        raise ValidationError("TOC must load exactly Phase5Diagnostics.lua")

    for entry in files:
        target = (DIAGNOSTICS_DIR / entry).resolve()
        try:
            target.relative_to(DIAGNOSTICS_DIR.resolve())
        except ValueError as exc:
            raise ValidationError(f"TOC entry escapes diagnostics directory: {entry}") from exc
        if not target.is_file():
            raise ValidationError(f"Missing TOC file: {entry}")

    return metadata, files


def build_package(output_path: Path, files: list[str]) -> None:
    output_path.parent.mkdir(parents=True, exist_ok=True)
    package_root = "ForeverAnnouncersPhase5"

    try:
        with zipfile.ZipFile(
            output_path, mode="w", compression=zipfile.ZIP_DEFLATED
        ) as archive:
            archive.write(TOC_PATH, f"{package_root}/{TOC_PATH.name}")
            for entry in files:
                archive.write(DIAGNOSTICS_DIR / entry, f"{package_root}/{entry}")

            readme = DIAGNOSTICS_DIR / README_NAME
            if readme.is_file():
                archive.write(readme, f"{package_root}/{README_NAME}")

            corrupt = archive.testzip()
            if corrupt is not None:
                raise ValidationError(f"ZIP integrity check failed at {corrupt}")
    except (OSError, zipfile.BadZipFile) as exc:
        raise ValidationError(f"Could not create diagnostics package: {exc}") from exc


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("dist/ForeverAnnouncersPhase5Diagnostics.zip"),
        help="Output ZIP path",
    )
    args = parser.parse_args()

    try:
        _, files = parse_manifest()
        build_package(args.output, files)
    except ValidationError as exc:
        print(f"Phase 5 diagnostics package failed: {exc}", file=sys.stderr)
        return 1

    print(f"Phase 5 diagnostics package created: {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
