#!/usr/bin/env python3
"""Unpack one or more TaleWeaver ``.adz`` bundles into this repository and rebuild ``library.json``.

    python scripts/add_adventure.py path/to/adventure.adz [more.adz ...] [--slug NAME]
    python scripts/add_adventure.py --rebuild
    python scripts/add_adventure.py --check

Each adventure lands in ``<slug>/`` (``adventure.adv`` + ``assets/``). A directory that
already holds the same ``origin_id`` is replaced, so a retitled adventure keeps its slug.
``library.json`` is then regenerated from every ``<slug>/adventure.adv``; the TaleWeaver
app reads it and fetches the listed files straight from this repository.

Nothing is committed or pushed - review the diff, then commit and push by hand
(or use ``scripts/update-library.sh`` / ``scripts/update-library.ps1``).
Standard library only.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import zipfile
from pathlib import Path, PurePosixPath

REPO_ROOT = Path(__file__).resolve().parent.parent
INDEX_PATH = REPO_ROOT / "library.json"
BLUEPRINT = "adventure.adv"
ASSETS = "assets"
INDEX_SCHEMA = 1
# Generous sanity cap; the app enforces its own download limit.
MAX_UNPACKED_BYTES = 500 * 1024 * 1024
SLUG_RE = re.compile(r"^[a-z0-9]+(-[a-z0-9]+)*$")
# Longest asset file name kept as-is; see _short_name().
MAX_ASSET_NAME = 80

ALLOWED_AGE_RATINGS: tuple[int, ...] = (0, 6, 12)
MAX_ALLOWED_AGE_RATING = 12
CONTENT_WARNING_IDS: tuple[str, ...] = (
    "mild_humor",
    "suggestive_themes",
    "fantasy_violence",
    "mild_horror",
    "horror",
    "strong_language",
    "substance_use",
    "graphic_violence",
    "sexual_content",
)
PROHIBITED_CONTENT_WARNINGS = frozenset(
    {"horror", "strong_language", "graphic_violence", "sexual_content"}
)


class AdventureError(Exception):
    """Invalid input; reported without a traceback (exit code 1)."""


def _fs(path: Path) -> str:
    """Path string that survives Windows' 260-character limit (some asset names are long)."""
    resolved = str(path.resolve())
    if os.name != "nt" or resolved.startswith("\\\\?\\"):
        return resolved
    return "\\\\?\\" + resolved


def slugify(title: str) -> str:
    """``"Professor Quark's Quantum Quest"`` -> ``"professor-quark-s-quantum-quest"``."""
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")


def _check_member(name: str) -> None:
    path = PurePosixPath(name)
    if "\\" in name or path.is_absolute() or ".." in path.parts or ":" in name:
        raise AdventureError(f"unsafe path in bundle: {name!r}")
    if name != BLUEPRINT and path.parts[0] != ASSETS:
        raise AdventureError(f"unexpected file in bundle: {name!r} (only {BLUEPRINT} and {ASSETS}/)")


def read_bundle(bundle: Path) -> tuple[dict, dict[str, bytes]]:
    """Return ``(adventure section of the manifest, {archive name: bytes})``."""
    try:
        archive = zipfile.ZipFile(bundle)
    except (OSError, zipfile.BadZipFile) as exc:
        raise AdventureError(f"cannot open {bundle}: {exc}") from exc
    with archive:
        members = [info for info in archive.infolist() if not info.is_dir()]
        for info in members:
            _check_member(info.filename)
        if sum(info.file_size for info in members) > MAX_UNPACKED_BYTES:
            raise AdventureError(f"{bundle} unpacks to more than {MAX_UNPACKED_BYTES} bytes")
        files = {info.filename: archive.read(info) for info in members}
    if BLUEPRINT not in files:
        raise AdventureError(f"{bundle} has no {BLUEPRINT} at the archive root")
    try:
        adventure = json.loads(files[BLUEPRINT].decode("utf-8")).get("adventure") or {}
    except (UnicodeDecodeError, ValueError, AttributeError) as exc:
        raise AdventureError(f"{BLUEPRINT} in {bundle} is not valid JSON: {exc}") from exc
    for key in ("origin_id", "title", "version"):
        if not adventure.get(key):
            raise AdventureError(f"{BLUEPRINT} in {bundle} has no adventure.{key}")
    _validate_content_rating(adventure, f"{BLUEPRINT} in {bundle}")
    return adventure, files


def _short_name(name: str) -> str:
    """Shorten an overlong asset file name; short names are returned unchanged.

    Repeated exports append the entity key again and again
    (``object_8b81_goblin-ledger_goblin-ledger_goblin-ledger_..._e0eb5ae1.jpg``). Such
    names break git checkouts and the importer on Windows (260-character paths), so
    consecutive duplicate segments are collapsed first; a name still over the limit keeps
    a readable prefix plus a hash of the original, which keeps it unique.
    """
    if len(name) <= MAX_ASSET_NAME:
        return name
    stem, dot, suffix = name.rpartition(".")
    if not dot:
        stem, suffix = name, ""
    segments = stem.split("_")
    collapsed = "_".join(s for i, s in enumerate(segments) if i == 0 or s != segments[i - 1])
    candidate = f"{collapsed}{dot}{suffix}"
    if len(candidate) <= MAX_ASSET_NAME:
        return candidate
    digest = hashlib.sha256(name.encode("utf-8")).hexdigest()[:8]
    room = MAX_ASSET_NAME - len(digest) - len(dot) - len(suffix) - 1
    return f"{collapsed[:room].rstrip('_-')}_{digest}{dot}{suffix}"


def shorten_asset_names(files: dict[str, bytes]) -> tuple[dict[str, bytes], int]:
    """Rename overlong assets and rewrite their references in the blueprint.

    Asset names carry a random/hash part, so a plain text replacement of the old file
    name inside ``adventure.adv`` only ever hits references to that file.
    """
    renames: dict[str, str] = {}
    for member in files:
        folder, _, filename = member.rpartition("/")
        short = _short_name(filename)
        if member != BLUEPRINT and short != filename:
            renames[member] = f"{folder}/{short}"
    if len(set(renames.values()) | (set(files) - set(renames))) != len(files):
        raise AdventureError("shortening asset names would make two of them collide")
    blueprint = files[BLUEPRINT].decode("utf-8")
    for old, new in renames.items():
        blueprint = blueprint.replace(old.rpartition("/")[2], new.rpartition("/")[2])
    renamed = {renames.get(name, name): data for name, data in files.items()}
    renamed[BLUEPRINT] = blueprint.encode("utf-8")
    return renamed, len(renames)


def _read_adventure(source_dir: Path) -> dict:
    blueprint = json.loads((source_dir / BLUEPRINT).read_text(encoding="utf-8"))
    return blueprint.get("adventure") or {}


def _source_dirs() -> list[Path]:
    return sorted(path.parent for path in REPO_ROOT.glob(f"*/{BLUEPRINT}"))


def _existing_dir(origin_id: str) -> Path | None:
    return next((d for d in _source_dirs() if _read_adventure(d).get("origin_id") == origin_id), None)


def _readme(adventure: dict) -> str:
    return f"# {adventure['title']}\n\n{adventure.get('teaser') or ''}\n"


def _validate_content_rating(adventure: dict, source_label: str) -> tuple[int, list[str]]:
    """Validate ``age_rating`` and ``content_warnings`` for this PG-13 (<= 12+) library."""
    age_rating = adventure.get("age_rating")
    if isinstance(age_rating, bool) or not isinstance(age_rating, int) or age_rating not in ALLOWED_AGE_RATINGS:
        raise AdventureError(
            f"{source_label} has invalid adventure.age_rating ({age_rating!r}); "
            "this official repository requires an integer age_rating in {0, 6, 12} "
            "(12+ / PG-13 maximum; see CONTENT_POLICY.md)"
        )

    raw_warnings = adventure.get("content_warnings")
    if raw_warnings is None:
        return age_rating, []
    if not isinstance(raw_warnings, list) or not all(isinstance(item, str) for item in raw_warnings):
        raise AdventureError(f"{source_label}: adventure.content_warnings must be a list of strings")

    seen: set[str] = set()
    warnings: list[str] = []
    for item in raw_warnings:
        tag = item.strip()
        if tag not in CONTENT_WARNING_IDS:
            raise AdventureError(
                f"{source_label}: unknown content warning {item!r}; "
                f"allowed IDs: {', '.join(CONTENT_WARNING_IDS)}"
            )
        if tag in PROHIBITED_CONTENT_WARNINGS:
            raise AdventureError(
                f"{source_label}: content warning {tag!r} is not permitted in this "
                "PG-13 (12+ maximum) repository; see CONTENT_POLICY.md"
            )
        if tag not in seen:
            seen.add(tag)
            warnings.append(tag)
    return age_rating, warnings


def _metadata_warnings(adventure: dict, files: list[str] | set[str]) -> list[str]:
    """Return soft warnings for missing recommended metadata fields."""
    warnings: list[str] = []
    if not adventure.get("teaser"):
        warnings.append("missing teaser")
    if not (adventure.get("creator") or adventure.get("author")):
        warnings.append("missing author/creator")
    if not adventure.get("language"):
        warnings.append("missing language")
    if not adventure.get("license"):
        warnings.append("missing license")
    cover = adventure.get("image_url") or ""
    if not cover or cover not in files:
        warnings.append("missing or broken cover image")
    return warnings


def install(adventure: dict, files: dict[str, bytes], slug: str | None) -> tuple[Path, str]:
    """Replace the adventure's source directory with the bundle contents."""
    existing = _existing_dir(adventure["origin_id"])
    action = "updated" if existing else "added"
    slug = slug or (existing.name if existing else slugify(adventure["title"]))
    if not SLUG_RE.fullmatch(slug):
        raise AdventureError(f"invalid slug {slug!r}; pass --slug with lowercase-kebab-case")
    target = REPO_ROOT / slug
    if existing and existing != target:
        raise AdventureError(
            f"{existing.name}/ already holds origin_id {adventure['origin_id']}; "
            f"drop --slug or remove that directory first"
        )
    if not existing and target.exists():
        raise AdventureError(f"{slug}/ exists but holds a different adventure; pass --slug")

    staging = REPO_ROOT / f".{slug}.staging"
    shutil.rmtree(_fs(staging), ignore_errors=True)
    for name, data in files.items():
        destination = staging / name
        os.makedirs(_fs(destination.parent), exist_ok=True)
        with open(_fs(destination), "wb") as handle:
            handle.write(data)
    readme = target / "README.md"
    if readme.is_file():
        shutil.copyfile(_fs(readme), _fs(staging / "README.md"))
    else:
        (staging / "README.md").write_text(_readme(adventure), encoding="utf-8", newline="\n")

    shutil.rmtree(_fs(target), ignore_errors=True)
    os.replace(_fs(staging), _fs(target))
    return target, action


def _asset_files(source_dir: Path) -> list[str]:
    """Relative POSIX names below ``assets/``; walks the long-path form, since
    ``Path.rglob`` silently skips names beyond 260 characters on Windows."""
    root = _fs(source_dir)
    names = []
    for folder, _, filenames in os.walk(_fs(source_dir / ASSETS)):
        relative = Path(os.path.relpath(folder, root)).as_posix()
        names.extend(f"{relative}/{filename}" for filename in filenames)
    return sorted(names)


def _index_entry(source_dir: Path) -> dict:
    adventure = _read_adventure(source_dir)
    age_rating, content_warnings = _validate_content_rating(adventure, f"{source_dir.name}/{BLUEPRINT}")
    files = [BLUEPRINT, *_asset_files(source_dir)]
    paths = [source_dir / name for name in files]
    cover = adventure.get("image_url") or ""
    return {
        "id": adventure.get("origin_id") or "",
        "slug": source_dir.name,
        "title": adventure.get("title") or source_dir.name,
        "teaser": adventure.get("teaser") or "",
        "version": adventure.get("version") or "",
        "author": adventure.get("creator") or adventure.get("author") or "",
        "language": adventure.get("language") or "",
        "license": adventure.get("license") or "",
        "age_rating": age_rating,
        "content_warnings": content_warnings,
        "cover": cover if cover in files else None,
        "size_bytes": sum(os.path.getsize(_fs(path)) for path in paths),
        "files": files,
    }


def build_index() -> dict:
    """The whole index is a function of the source tree: no timestamps, sorted by slug."""
    return {
        "schema": INDEX_SCHEMA,
        "adventures": [_index_entry(source_dir) for source_dir in _source_dirs()],
    }


def write_index() -> int:
    index = build_index()
    text = json.dumps(index, indent=2, ensure_ascii=False) + "\n"
    INDEX_PATH.write_text(text, encoding="utf-8", newline="\n")
    return len(index["adventures"])


def check_index() -> int:
    """Validate all adventure directories and verify ``library.json`` is up to date."""
    seen_ids: dict[str, str] = {}
    for source_dir in _source_dirs():
        if not SLUG_RE.fullmatch(source_dir.name):
            raise AdventureError(f"invalid directory slug {source_dir.name!r}; expected lowercase-kebab-case")
        try:
            adventure = _read_adventure(source_dir)
        except (OSError, UnicodeDecodeError, ValueError, AttributeError) as exc:
            raise AdventureError(f"{source_dir.name}/{BLUEPRINT} is not valid JSON: {exc}") from exc
        for key in ("origin_id", "title", "version"):
            if not adventure.get(key):
                raise AdventureError(f"{source_dir.name}/{BLUEPRINT} has no adventure.{key}")
        _validate_content_rating(adventure, f"{source_dir.name}/{BLUEPRINT}")
        origin_id = adventure["origin_id"]
        if origin_id in seen_ids:
            raise AdventureError(
                f"duplicate adventure.origin_id {origin_id!r} in {seen_ids[origin_id]}/ and {source_dir.name}/"
            )
        seen_ids[origin_id] = source_dir.name
        files = {BLUEPRINT, *_asset_files(source_dir)}
        for warning in _metadata_warnings(adventure, files):
            print(f"warning: {source_dir.name}: {warning}")

    expected = json.dumps(build_index(), indent=2, ensure_ascii=False) + "\n"
    if not INDEX_PATH.is_file():
        raise AdventureError("library.json does not exist; run: python scripts/add_adventure.py --rebuild")
    with open(_fs(INDEX_PATH), "r", encoding="utf-8", newline="") as handle:
        current = handle.read()
    if current != expected:
        raise AdventureError("library.json is out of date; run: python scripts/add_adventure.py --rebuild")
    return len(seen_ids)


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("bundles", nargs="*", type=Path, help=".adz file(s) to add or update")
    parser.add_argument("--slug", help="directory name for a new adventure (default: from the title)")
    parser.add_argument("--rebuild", action="store_true", help="only regenerate library.json")
    parser.add_argument("--check", action="store_true", help="verify adventures and check that library.json is up to date")
    parser.add_argument("--report-json", type=Path, help="write a JSON summary of processed adventures to PATH")
    args = parser.parse_args(argv)

    if args.check:
        if args.bundles or args.rebuild or args.slug:
            parser.error("--check cannot be combined with .adz files, --rebuild, or --slug")
        try:
            count = check_index()
        except AdventureError as exc:
            print(f"error: {exc}", file=sys.stderr)
            return 1
        print(f"OK: library.json is up to date ({count} adventures)")
        return 0

    if not args.bundles and not args.rebuild:
        parser.error("give one or more .adz files, --rebuild, or --check")
    if args.slug and len(args.bundles) != 1:
        parser.error("--slug can only be used with a single .adz file")

    records: list[dict] = []
    try:
        for bundle in args.bundles:
            adventure, files = read_bundle(bundle)
            age_rating, content_warnings = _validate_content_rating(adventure, str(bundle))
            files, shortened = shorten_asset_names(files)
            target, action = install(adventure, files, args.slug)
            warnings = _metadata_warnings(adventure, set(files))
            records.append(
                {
                    "slug": target.name,
                    "title": adventure["title"],
                    "version": adventure["version"],
                    "age_rating": age_rating,
                    "content_warnings": content_warnings,
                    "action": action,
                    "warnings": warnings,
                }
            )
            print(f"unpacked {len(files)} files -> {target.name}/ ({adventure['title']} v{adventure['version']}, {action})")
            if shortened:
                print(f"shortened {shortened} overlong asset name(s) and updated {BLUEPRINT}")
            for warning in warnings:
                print(f"warning: {target.name}: {warning}")
        count = write_index()
        if args.report_json:
            report = json.dumps({"adventures": records, "total": count}, indent=2, ensure_ascii=False) + "\n"
            args.report_json.write_text(report, encoding="utf-8", newline="\n")
    except AdventureError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1
    print(f"wrote {INDEX_PATH.name}: {count} adventures - review, then commit and push")
    return 0


if __name__ == "__main__":
    sys.exit(main())
