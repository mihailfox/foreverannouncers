#!/usr/bin/env python3
"""Validate a WoW addon TOC and optionally build a clean release-style ZIP."""

from __future__ import annotations

import argparse
import re
import sys
import zipfile
from pathlib import Path, PurePosixPath


REQUIRED_METADATA = ("Interface", "Title", "Version", "SavedVariables")
EXPECTED_SAVED_VARIABLE = "ForeverAnnouncersDB"
EXPECTED_FIRST_FILE = "Core.lua"
ADDON_FOLDER = "ForeverAnnouncers"


class TocValidationError(Exception):
    """Raised when the addon manifest is inconsistent."""


def parse_toc(toc_path: Path) -> tuple[dict[str, str], list[str]]:
    metadata: dict[str, str] = {}
    files: list[str] = []

    try:
        lines = toc_path.read_text(encoding="utf-8-sig").splitlines()
    except OSError as exc:
        raise TocValidationError(f"Cannot read {toc_path}: {exc}") from exc

    for line_number, raw_line in enumerate(lines, start=1):
        line = raw_line.strip()
        if not line or line.startswith("#"):
            if line.startswith("##"):
                key, separator, value = line[2:].partition(":")
                if not separator:
                    raise TocValidationError(
                        f"{toc_path}:{line_number}: malformed metadata line"
                    )
                key = key.strip()
                value = value.strip()
                if not key:
                    raise TocValidationError(
                        f"{toc_path}:{line_number}: empty metadata key"
                    )
                if key in metadata:
                    raise TocValidationError(
                        f"{toc_path}:{line_number}: duplicate metadata key {key!r}"
                    )
                metadata[key] = value
            continue

        normalized = line.replace("\\", "/")
        manifest_path = PurePosixPath(normalized)
        if manifest_path.is_absolute() or ".." in manifest_path.parts:
            raise TocValidationError(
                f"{toc_path}:{line_number}: unsafe manifest path {line!r}"
            )
        if normalized.startswith("./"):
            normalized = normalized[2:]
        if not normalized:
            raise TocValidationError(
                f"{toc_path}:{line_number}: empty file entry"
            )
        files.append(normalized)

    return metadata, files


def validate_toc(toc_path: Path) -> list[str]:
    if not toc_path.is_file():
        raise TocValidationError(f"TOC file does not exist: {toc_path}")

    metadata, files = parse_toc(toc_path)
    root = toc_path.resolve().parent

    missing_metadata = [key for key in REQUIRED_METADATA if not metadata.get(key)]
    if missing_metadata:
        raise TocValidationError(
            "Missing required metadata: " + ", ".join(missing_metadata)
        )

    if not re.fullmatch(r"\d+(?:\s*,\s*\d+)*", metadata["Interface"]):
        raise TocValidationError(
            f"Invalid Interface metadata: {metadata['Interface']!r}"
        )

    saved_variables = metadata["SavedVariables"].split()
    if EXPECTED_SAVED_VARIABLE not in saved_variables:
        raise TocValidationError(
            f"SavedVariables must include {EXPECTED_SAVED_VARIABLE}"
        )

    if not files:
        raise TocValidationError("TOC does not reference any files")

    duplicates: set[str] = set()
    seen: set[str] = set()
    for entry in files:
        normalized = entry.casefold()
        if normalized in seen:
            duplicates.add(entry)
        seen.add(normalized)

    if duplicates:
        raise TocValidationError(
            "Duplicate TOC file entries: " + ", ".join(sorted(duplicates))
        )

    if files[0] != EXPECTED_FIRST_FILE:
        raise TocValidationError(
            f"{EXPECTED_FIRST_FILE} must be the first TOC file entry"
        )

    for entry in files:
        candidate = (root / Path(*PurePosixPath(entry).parts)).resolve()
        try:
            candidate.relative_to(root)
        except ValueError as exc:
            raise TocValidationError(
                f"Manifest entry escapes addon directory: {entry!r}"
            ) from exc
        if not candidate.is_file():
            raise TocValidationError(f"Referenced file does not exist: {entry}")

    # Every top-level Lua module must be loaded by the manifest. Nested test
    # helpers are intentionally excluded from the distributable addon root.
    manifest_lua = {
        entry.casefold()
        for entry in files
        if PurePosixPath(entry).suffix.lower() == ".lua"
    }
    unreferenced = sorted(
        path.name
        for path in root.glob("*.lua")
        if path.is_file() and path.name.casefold() not in manifest_lua
    )
    if unreferenced:
        raise TocValidationError(
            "Top-level Lua files missing from TOC: " + ", ".join(unreferenced)
        )

    return files


def build_package(toc_path: Path, files: list[str], output_path: Path) -> None:
    root = toc_path.resolve().parent
    output_path.parent.mkdir(parents=True, exist_ok=True)

    try:
        with zipfile.ZipFile(
            output_path, mode="w", compression=zipfile.ZIP_DEFLATED
        ) as archive:
            archive.write(toc_path, f"{ADDON_FOLDER}/{toc_path.name}")
            for entry in files:
                source = root / Path(*PurePosixPath(entry).parts)
                archive.write(source, f"{ADDON_FOLDER}/{entry}")

            corrupt_member = archive.testzip()
            if corrupt_member is not None:
                raise TocValidationError(
                    f"Generated ZIP failed integrity check at {corrupt_member}"
                )
    except (OSError, zipfile.BadZipFile) as exc:
        raise TocValidationError(f"Could not build package {output_path}: {exc}") from exc


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--toc",
        type=Path,
        default=Path("ForeverAnnouncers.toc"),
        help="Path to addon TOC (default: ForeverAnnouncers.toc)",
    )
    parser.add_argument(
        "--package-output",
        type=Path,
        help="Optionally create a ZIP containing only the TOC and its referenced files",
    )
    args = parser.parse_args()

    try:
        files = validate_toc(args.toc)
        print(
            f"TOC validation passed: {args.toc} "
            f"({len(files)} referenced files)"
        )
        if args.package_output:
            build_package(args.toc, files, args.package_output)
            print(f"Addon package created: {args.package_output}")
    except TocValidationError as exc:
        print(f"TOC validation failed: {exc}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
