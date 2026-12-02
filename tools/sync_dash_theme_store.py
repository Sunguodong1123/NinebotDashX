#!/usr/bin/env python3
"""Discover upstream Dash themes and publish their portable layouts to DashX's stores."""

from __future__ import annotations

import argparse
from dataclasses import asdict
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import re
import subprocess
import sys
from urllib.parse import quote

from .dash_theme_source import UpstreamTheme, discover_themes, verify_license
from .export_dash_vector_theme import export_theme
from .theme_store import (
    MAX_VECTOR_BYTES, SOURCE_ROOT, STORE_DIRECTORIES, encode, generate, read_json, same_bytes, validate_bundle,
    write_atomically,
)


UPSTREAM_URL = "https://github.com/zyfzsi/NinebotDash"
TAG_PATTERN = re.compile(r"v[0-9]+\.[0-9]+\.[0-9]+", re.ASCII)
REVISION_PATTERN = re.compile(r"[0-9a-f]{40}", re.ASCII)
# Include the upstream IDs used for existing built-ins as well as DashX's own IDs.
BUILT_IN = {
    "sport", "trackpro", "daylight", "bmwsport", "hyperdrive", "firefly", "blade",
    "kinetik", "virtualcockpit", "navhud", "warptunnel",
    "cockpit", "cyber", "hyper", "motosport", "track", "warp",
}
VALUE_MAP = {
    "clock": "duration",
    "time": "duration",
    "motorPower": "power",
    "longitudinalG": "power",
    "tripDistanceKm": "distance",
    "batteryPercent": "battery",
}
REQUIRED_VALUES = ("duration", "power", "distance", "battery")
REQUIRED_WIDGETS = ("tires", "nos", "navigation")


def pinned_revision(upstream: Path, tag: str) -> str:
    if not TAG_PATTERN.fullmatch(tag):
        raise ValueError("expected a stable vMAJOR.MINOR.PATCH tag")

    def resolve(ref: str) -> str:
        result = subprocess.run(
            ["git", "-C", str(upstream), "rev-parse", "--verify", ref],
            check=True, text=True, capture_output=True,
        ).stdout.strip()
        if not REVISION_PATTERN.fullmatch(result):
            raise ValueError("unexpected upstream commit hash")
        return result

    revision = resolve(f"refs/tags/{tag}^{{commit}}")
    if resolve("HEAD^{commit}") != revision:
        raise ValueError("upstream checkout does not match the requested tag")
    return revision


def portable_layout(upstream: Path, theme: UpstreamTheme, platform: str, *, vector=False) -> Path | None:
    swift = upstream / theme.relative_path
    # A platform-specific layout takes precedence over a compatible portable layout.
    extension = "dashx-v2.json" if vector else "dashx.json"
    for suffix in (f".{platform}.{extension}", f".{extension}"):
        layout = swift.with_suffix(suffix)
        if layout.exists() or layout.is_symlink():
            return layout
    return None


def convert(layout: Path, theme: UpstreamTheme, revision: str, modified: str) -> dict:
    raw = read_json(layout)
    if not isinstance(raw, dict) or type(raw.get("schema")) is not int or raw["schema"] != 1:
        raise ValueError("portable layout must declare schema 1")
    original = raw.get("layers")
    if not isinstance(original, list) or not all(isinstance(layer, dict) for layer in original):
        raise ValueError("portable layout must declare a list of drawing layers")

    layers = []
    for item in original:
        layer = dict(item)
        key = layer.get("key")
        if layer.get("kind") == "value" and isinstance(key, str):
            layer["key"] = VALUE_MAP.get(key, key)
        layers.append(layer)

    values = {layer["key"] for layer in layers if layer.get("kind") == "value"
              and isinstance(layer.get("key"), str)}
    drawn = {layer["kind"] for layer in layers if isinstance(layer.get("kind"), str)}
    anchors = raw.get("anchors", {})
    allowed = set(REQUIRED_VALUES + REQUIRED_WIDGETS)
    if not isinstance(anchors, dict) or not anchors.keys() <= allowed:
        raise ValueError("unknown portable anchor key")

    # The layout supplies reserved coordinates for missing DashX widgets.
    for name in REQUIRED_VALUES + REQUIRED_WIDGETS:
        if name in (values if name in REQUIRED_VALUES else drawn):
            continue
        position = anchors.get(name)
        if not isinstance(position, dict):
            raise ValueError(f"missing layout anchor for {name}")
        kind = {"kind": "value", "key": name} if name in REQUIRED_VALUES else {"kind": name}
        layers.append({**position, **kind})

    if any(layer.get("opacity", 1) == 0 and (
        layer.get("kind") in REQUIRED_WIDGETS or
        (layer.get("kind") == "value" and layer.get("key") in (*REQUIRED_VALUES, "speed"))
    ) for layer in layers):
        raise ValueError("required DashX readings cannot be invisible")

    source_url = f"{UPSTREAM_URL}/blob/{revision}/{quote(theme.relative_path, safe='/')}"
    return validate_bundle({
        "schema": 1, "id": theme.id, "title": theme.name,
        "subtitle": theme.short_tag or theme.subtitle[:100], "background": raw.get("background"),
        "layers": layers,
        "attribution": {
            "author": theme.author, "authorUrl": theme.author_url,
            "sourceUrl": source_url, "modified": modified,
        },
    }, str(layout))


def convert_vector(layout: Path, theme: UpstreamTheme, revision: str, modified: str) -> dict:
    raw = read_json(layout, maximum=MAX_VECTOR_BYTES)
    if not isinstance(raw, dict) or type(raw.get("schema")) is not int or raw["schema"] != 2:
        raise ValueError("vector layout must declare schema 2")
    bundle = validate_bundle({
        "schema": 2, "id": theme.id, "title": theme.name, "subtitle": theme.subtitle,
        "attribution": {"author": theme.author, "authorUrl": theme.author_url,
                        "sourceUrl": f"{UPSTREAM_URL}/blob/{revision}/{quote(theme.relative_path, safe='/')}",
                        "modified": modified},
        **{field: raw.get(field) for field in ("paths", "background", "layers", "navigation")},
    }, str(layout))
    ops = {op[0] for op in bundle["layers"]}
    values = {op[1] for op in bundle["layers"] if op[0] == "value"}
    if not ({"power", "tires"} <= ops and {"nosTrack", "nosArc"} & ops
            and {"duration", "distance"} <= values and bundle["navigation"]):
        raise ValueError("vector layout needs live power, tires, NOS, duration, distance and navigation")
    return bundle


def sync(upstream: Path, tag: str, stores: list[tuple[str, Path, Path]], approved: Path,
         modified: str) -> dict:
    revision = pinned_revision(upstream, tag)
    verify_license(upstream, approved)
    themes, issues = discover_themes(upstream)
    report = {
        "tag": tag, "revision": revision, "discovered": len(themes), "added": [],
        "updated": [], "existing": [], "needs_adaptation": [], "issues": [asdict(issue) for issue in issues],
    }
    pending = []
    for theme in themes:
        if theme.id in BUILT_IN:
            continue
        vector = None
        vector_problem = None
        try:
            vector = export_theme(theme, revision)
        except (ValueError, KeyError, IndexError) as error:
            vector_problem = str(error)
        for platform, sources, _ in stores:
            status = {"id": theme.id, "platform": platform, "source": theme.relative_path}
            target = sources / f"{theme.id}.json"
            if target.exists() or target.is_symlink():
                report["existing"].append(status)
                continue
            platform_vector = vector
            vector_layout = portable_layout(upstream, theme, platform, vector=True)
            if vector_layout is not None:
                try:
                    platform_vector = convert_vector(vector_layout, theme, revision, modified)
                except (OSError, ValueError, RecursionError) as error:
                    report["needs_adaptation"].append({**status, "reason": str(error)})
                    continue
            if platform_vector is not None:
                target = sources / "vector" / f"{theme.id}.json"
                bundle = validate_bundle(platform_vector, theme.relative_path)
                content = encode(bundle, str(target), maximum=MAX_VECTOR_BYTES)
                existed = target.exists()
                record = {**status, "schema": 2}
                if same_bytes(target, content):
                    report["existing"].append(record)
                else:
                    pending.append((target, content))
                    report["updated" if existed else "added"].append(record)
                continue
            if vector_problem is not None:
                report["needs_adaptation"].append({**status, "reason": vector_problem})
                continue
            layout = portable_layout(upstream, theme, platform)
            if layout is None:
                report["needs_adaptation"].append({**status, "reason": "layout requires Swift renderer adaptation"})
                continue
            try:
                bundle = convert(layout, theme, revision, modified)
                content = encode(bundle, str(target))
            except (OSError, ValueError, RecursionError) as error:
                report["needs_adaptation"].append({**status, "reason": str(error)})
                continue
            pending.append((target, content))
            report["added"].append(status)

    for target, content in pending:
        target.parent.mkdir(parents=True, exist_ok=True)
        write_atomically(target, content)
    if pending:
        generate(stores)
    return report


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--upstream", required=True, type=Path)
    parser.add_argument("--tag", required=True)
    parser.add_argument("--report", required=True, type=Path)
    args = parser.parse_args()
    modified = datetime.now(timezone(timedelta(hours=8))).date().isoformat()
    stores = [(platform, SOURCE_ROOT / platform, path)
              for platform, path in STORE_DIRECTORIES.items()]
    try:
        report = sync(args.upstream.resolve(), args.tag, stores, SOURCE_ROOT, modified)
        args.report.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    except (OSError, ValueError, RecursionError, subprocess.CalledProcessError) as error:
        print(f"Theme sync failed: {error}", file=sys.stderr)
        return 1
    print(f"{report['tag']}: {report['discovered']} themes inspected, "
          f"{len(report['added'])} platform entries added, "
          f"{len(report['updated'])} updated, "
          f"{len(report['needs_adaptation'])} platform entries need adaptation.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
