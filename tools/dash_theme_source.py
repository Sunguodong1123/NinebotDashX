"""Read NinebotDash theme declarations from a checkout without executing source."""

from __future__ import annotations

from dataclasses import dataclass
import os
from pathlib import Path
import re
import stat
from urllib.parse import urlsplit


THEME_PATH = Path("Sources/NinebotDashCore/Themes")
MAX_SOURCE_BYTES = 256 * 1024
MAX_TREE_BYTES = 16 * 1024 * 1024
MAX_TREE_ENTRIES = 2048
MAX_DIRECTORY_DEPTH = 8
MAX_LICENSE_BYTES = 128 * 1024
MAX_METADATA_LINES = 64
MARKER = "// @ninebot-theme"
FIELD = re.compile(r"//[ \t]+([A-Za-z][A-Za-z0-9]*):[ \t]*(.*)")
ID = re.compile(r"[a-z][a-z0-9_-]{0,47}")
SWIFT_IDENTIFIER = re.compile(r"[A-Za-z_][A-Za-z0-9_]{0,79}")
PATH_COMPONENT = re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,79}")
TARGET = re.compile(r"[a-z0-9]+(?:[.-][a-z0-9]+)*")


@dataclass(frozen=True)
class UpstreamTheme:
    id: str
    source_id: str
    name: str
    subtitle: str
    short_tag: str
    author: str
    author_url: str
    appearance: str
    entry: str
    brands: tuple[str, ...]
    screens: tuple[str, ...]
    navigation: bool | None
    source: str
    relative_path: str


@dataclass(frozen=True)
class DiscoveryIssue:
    relative_path: str
    reason: str
    id: str | None = None


def _directory(path: Path) -> None:
    try:
        mode = path.lstat().st_mode
    except OSError as exc:
        raise ValueError(f"Missing or unreadable directory {path.name}") from exc
    if not stat.S_ISDIR(mode):
        raise ValueError(f"Expected a real directory for {path.name}")


def _read_regular(path: Path, limit: int) -> bytes:
    # Open without following the final component or blocking on a non-regular file.
    try:
        descriptor = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
    except OSError as exc:
        raise ValueError(f"Cannot read {path.name} as a regular file") from exc
    with os.fdopen(descriptor, "rb") as stream:
        if not stat.S_ISREG(os.fstat(stream.fileno()).st_mode):
            raise ValueError(f"Expected a regular file for {path.name}")
        data = stream.read(limit + 1)
    if len(data) > limit:
        raise ValueError(f"{path.name} exceeds {limit // 1024} KiB")
    return data


def verify_license(upstream: Path, approved: Path) -> None:
    """Require the exact license and notice already distributed by the local store."""
    _directory(upstream)
    _directory(approved)
    for name in ("LICENSE", "NOTICE"):
        actual = _read_regular(upstream / name, MAX_LICENSE_BYTES)
        expected = _read_regular(approved / name, MAX_LICENSE_BYTES)
        if not expected or actual != expected:
            raise ValueError(f"Upstream {name} differs from the approved store copy")


def _metadata_block(lines: list[str], start: int) -> list[tuple[str, str]]:
    fields = []
    for line in lines[start + 1 : start + MAX_METADATA_LINES + 2]:
        match = FIELD.fullmatch(line)
        if not match:
            break
        fields.append((match[1], match[2].strip()))
    return fields


def _required_text(fields: dict[str, str], key: str, maximum: int) -> str:
    value = fields.get(key, "")
    if not 1 <= len(value) <= maximum or not value.isprintable():
        raise ValueError(f"Invalid or missing {key}")
    return value


def _target_list(fields: dict[str, str], key: str) -> tuple[str, ...]:
    tokens = tuple(item.strip() for item in fields.get(key, "all").split(","))
    if (
        len(tokens) > 16
        or any(len(item) > 24 or not TARGET.fullmatch(item) for item in tokens)
        or len(set(tokens)) != len(tokens)
        or ("all" in tokens and tokens != ("all",))
    ):
        raise ValueError(f"Invalid {key} list")
    return tokens


def _author_url(fields: dict[str, str]) -> str:
    raw = _required_text(fields, "authorUrl", 300)
    try:
        parsed = urlsplit(raw)
    except ValueError as exc:
        raise ValueError("Invalid authorUrl") from exc
    if parsed.scheme != "https" or parsed.netloc.lower() != "github.com" or any(c.isspace() for c in raw):
        raise ValueError("authorUrl must be an HTTPS GitHub URL")
    return raw


def _parse(
    source: str,
    relative: str,
    lines: list[str],
    markers: list[int],
    pairs: list[tuple[str, str]],
) -> UpstreamTheme:
    if len(markers) != 1:
        raise ValueError("Multiple theme metadata markers")
    marker = markers[0]
    preamble = lines[:marker]
    if marker >= MAX_METADATA_LINES or any(
        line.strip() and not line.startswith("//")
        and not re.fullmatch(r"import [A-Za-z_][A-Za-z0-9_.]*", line)
        for line in preamble
    ):
        raise ValueError("Expected the theme metadata marker in the source header")
    licenses = [line.partition(":")[2].strip() for line in preamble if line.startswith("// SPDX-License-Identifier:")]
    if licenses != ["GPL-3.0-only"]:
        raise ValueError("Missing or incompatible source SPDX license declaration")
    metadata = dict(pairs)
    if len(pairs) > MAX_METADATA_LINES:
        raise ValueError("Theme metadata exceeds the supported header size")
    if len(metadata) != len(pairs):
        raise ValueError("Duplicate theme metadata field")
    source_id = metadata.get("id", "")
    if not ID.fullmatch(source_id):
        raise ValueError("Invalid or missing theme ID")
    name = _required_text(metadata, "name", 40)
    short_tag = _required_text(metadata, "shortTag", 100) if metadata.get("shortTag") else ""
    subtitle = _required_text(metadata, "subtitle", 100) if metadata.get("subtitle") else short_tag
    if not subtitle:
        raise ValueError("Missing subtitle and shortTag")
    appearance = metadata.get("appearance")
    if appearance not in ("dark", "light"):
        raise ValueError("Invalid or missing appearance")
    entry = metadata.get("entry", "")
    if not SWIFT_IDENTIFIER.fullmatch(entry) or not re.search(rf"(?m)^public func {entry}[ \t]*\(", source):
        raise ValueError("Missing or invalid public theme entry declaration")
    navigation = metadata.get("navigation")
    if navigation not in (None, "true", "false"):
        raise ValueError("Invalid navigation flag")
    return UpstreamTheme(
        id=source_id.replace("_", "-"),
        source_id=source_id,
        name=name,
        subtitle=subtitle,
        short_tag=short_tag,
        author=_required_text(metadata, "author", 120),
        author_url=_author_url(metadata),
        appearance=appearance,
        entry=entry,
        brands=_target_list(metadata, "brands"),
        screens=_target_list(metadata, "screens"),
        navigation=None if navigation is None else navigation == "true",
        source=source,
        relative_path=relative,
    )


def discover_themes(upstream: Path) -> tuple[list[UpstreamTheme], list[DiscoveryIssue]]:
    """Discover valid declarations under the fixed theme tree and report skipped ones."""
    root = upstream
    _directory(root)
    for part in THEME_PATH.parts:
        root = root / part
        _directory(root)

    pending = [(root, 0)]
    visited = 0
    total_bytes = 0
    issues: list[DiscoveryIssue] = []
    candidates: list[UpstreamTheme] = []
    claims: dict[str, set[str]] = {}

    while pending:
        directory, depth = pending.pop()
        for path in sorted(directory.iterdir()):
            visited += 1
            if visited > MAX_TREE_ENTRIES:
                raise ValueError("Upstream theme tree exceeds the supported entry count")
            if path.name.startswith("."):
                continue
            relative = path.relative_to(upstream).as_posix()
            mode = path.lstat().st_mode
            if stat.S_ISLNK(mode):
                issues.append(DiscoveryIssue(relative, "Symlinked theme path"))
                continue
            if stat.S_ISDIR(mode):
                if depth == MAX_DIRECTORY_DEPTH or not PATH_COMPONENT.fullmatch(path.name):
                    issues.append(DiscoveryIssue(relative, "Unsupported theme directory"))
                else:
                    pending.append((path, depth + 1))
                continue
            if path.suffix != ".swift":
                continue
            if not PATH_COMPONENT.fullmatch(path.name) or len(relative) > 180:
                issues.append(DiscoveryIssue(relative, "Unsupported theme source path"))
                continue

            try:
                data = _read_regular(path, MAX_SOURCE_BYTES)
                source = data.decode("utf-8")
            except (ValueError, UnicodeError) as exc:
                issues.append(DiscoveryIssue(relative, str(exc)))
                continue

            total_bytes += len(data)
            if total_bytes > MAX_TREE_BYTES:
                raise ValueError("Upstream theme tree exceeds the supported source size")
            lines = source.splitlines()
            markers = [i for i, line in enumerate(lines) if line == MARKER]
            if not markers:
                continue
            pairs = _metadata_block(lines, markers[0])
            claimed = set()
            for marker in markers:
                for key, value in _metadata_block(lines, marker):
                    if key == "id" and ID.fullmatch(value):
                        claimed.add(value.replace("_", "-"))
            for theme_id in claimed:
                claims.setdefault(theme_id, set()).add(relative)
            try:
                candidates.append(_parse(source, relative, lines, markers, pairs))
            except ValueError as exc:
                issue_id = next(iter(claimed)) if len(claimed) == 1 else None
                issues.append(DiscoveryIssue(relative, str(exc), issue_id))

    conflicts = {theme_id for theme_id, paths in claims.items() if len(paths) > 1}
    for theme_id in sorted(conflicts):
        for relative in sorted(claims[theme_id]):
            issues.append(DiscoveryIssue(relative, "Duplicate theme ID after normalization", theme_id))
    themes = sorted((theme for theme in candidates if theme.id not in conflicts), key=lambda theme: theme.id)
    issues.sort(key=lambda issue: (issue.relative_path, issue.reason, issue.id or ""))
    return themes, issues
