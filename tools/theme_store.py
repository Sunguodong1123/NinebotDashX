#!/usr/bin/env python3
"""Validate data-only theme bundles and generate the DashX Theme Store catalog."""

from __future__ import annotations

import argparse
from datetime import date
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import sys
from tempfile import NamedTemporaryFile
from urllib.parse import urlsplit


ROOT = Path(__file__).resolve().parents[1]
SOURCE_ROOT = ROOT / "theme-store-src"
STORE_DIRECTORIES = {
    "ios": ROOT / "ios/NinebotDashX/NinebotThemes/store/v1",
    "android": ROOT / "android/app/src/main/assets/theme-store/v1",
}
MAX_BYTES = 64 * 1024
MAX_THEMES = 256
ID_PATTERN = re.compile(r"[a-z][a-z0-9-]{0,47}", re.ASCII)
COLOR_PATTERN = re.compile(r"#[0-9A-Fa-f]{6}", re.ASCII)
OBJECT_NAME = re.compile(r"[0-9a-f]{64}\.json", re.ASCII)
KINDS = {"rect", "ellipse", "pulse", "arc", "text", "value", "tires", "nos", "navigation"}
VALUE_KEYS = {
    "speed", "speedUnit", "power", "duration", "distance", "battery", "maxSpeed",
    "averageSpeed", "range", "voltage", "heading",
}
NUMERIC_OPTIONS = {
    "size": (8, 160),
    "opacity": (0, 1),
    "stroke": (1, 32),
    "start": (-360, 360),
    "sweep": (1, 360),
    "period": (0.75, 8),
}


def fail(field: str, message: str) -> None:
    raise ValueError(f"{field}: {message}")


def read_json(path: Path, *, digest: str | None = None) -> object:
    def unique_fields(pairs):
        fields = {}
        for key, value in pairs:
            if key in fields:
                fail(str(path), f"duplicate JSON field {key!r}")
            fields[key] = value
        return fields

    def reject_constant(value):
        fail(str(path), f"non-finite JSON number {value}")

    if path.is_symlink() or not path.is_file():
        fail(str(path), "expected a regular JSON file")
    with path.open("rb") as file:
        data = file.read(MAX_BYTES + 1)
    if len(data) > MAX_BYTES:
        fail(str(path), "exceeds 64 KiB")
    if digest is not None and sha256(data).hexdigest() != digest:
        fail(str(path), "historical object SHA-256 does not match its filename")
    try:
        return json.loads(data.decode("utf-8"), object_pairs_hook=unique_fields, parse_constant=reject_constant)
    except (UnicodeDecodeError, json.JSONDecodeError) as error:
        fail(str(path), str(error))


def text(value: object, field: str, minimum: int, maximum: int) -> str:
    if not isinstance(value, str) or not minimum <= len(value) <= maximum:
        fail(field, f"expected text with {minimum}…{maximum} characters")
    try:
        value.encode("utf-8")
    except UnicodeEncodeError:
        fail(field, "expected valid Unicode text")
    return value


def number(value: object, field: str, minimum: float, maximum: float) -> int | float:
    if type(value) not in (int, float) or not minimum <= value <= maximum or not math.isfinite(value):
        fail(field, f"expected a finite number from {minimum} to {maximum}")
    return value


def choice(value: object, field: str, choices: set[str]) -> str:
    if not isinstance(value, str) or value not in choices:
        fail(field, f"expected one of {', '.join(sorted(choices))}")
    return value


def color(value: object, field: str) -> str:
    if not isinstance(value, str) or not COLOR_PATTERN.fullmatch(value):
        fail(field, "expected #RRGGBB")
    return value


def validate_layer(data: object, field: str) -> dict:
    if not isinstance(data, dict):
        fail(field, "expected an object")
    kind = choice(data.get("kind"), field + ".kind", KINDS)
    coords = data.get("rect")
    if not isinstance(coords, list) or len(coords) != 4:
        fail(field + ".rect", "expected [x, y, w, h]")
    x, y, width, height = (
        number(value, f"{field}.rect[{i}]", 0, limit)
        for i, (value, limit) in enumerate(zip(coords, (848, 480, 848, 480)))
    )
    if width == 0 or height == 0 or x + width > 848 or y + height > 480:
        fail(field + ".rect", "expected an area greater than zero inside 848×480")
    layer = {"kind": kind, "rect": [x, y, width, height], "color": color(data.get("color"), field + ".color")}
    for option, (minimum, maximum) in NUMERIC_OPTIONS.items():
        if option in data:
            layer[option] = number(data[option], f"{field}.{option}", minimum, maximum)
    if "align" in data:
        layer["align"] = choice(data["align"], field + ".align", {"left", "center", "right"})
    if kind == "text" or "text" in data:
        layer["text"] = text(data.get("text"), field + ".text", 0, 80)
    if kind == "value":
        layer["key"] = choice(data.get("key"), field + ".key", VALUE_KEYS)
    elif kind == "arc" and "key" in data:
        layer["key"] = choice(data["key"], field + ".key", {"speed", "battery"})
    elif "key" in data:
        fail(field + ".key", "supported on arc and value layers")
    return layer


def validate_attribution(data: object, field: str) -> dict:
    if not isinstance(data, dict):
        fail(field, "expected an attribution object")
    author = text(data.get("author"), field + ".author", 1, 120)
    if not author.strip() or not author.isprintable():
        fail(field + ".author", "expected a printable author name")
    modified = text(data.get("modified"), field + ".modified", 10, 10)
    if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", modified):
        fail(field + ".modified", "expected yyyy-mm-dd")
    try:
        date.fromisoformat(modified)
    except ValueError:
        fail(field + ".modified", "expected a valid date")

    attribution = {"author": author, "modified": modified}
    for key in ("authorUrl", "sourceUrl"):
        location = f"{field}.{key}"
        url = text(data.get(key), location, 1, 300)
        if not url.isprintable() or any(character.isspace() for character in url):
            fail(location, "expected an HTTPS github.com URL")
        try:
            parsed = urlsplit(url)
        except ValueError:
            fail(location, "expected an HTTPS github.com URL")
        if parsed.scheme != "https" or parsed.netloc.lower() != "github.com":
            fail(location, "expected an HTTPS github.com URL")
        attribution[key] = url
    return attribution


def validate_bundle(data: object, field: str) -> dict:
    if not isinstance(data, dict):
        fail(field, "expected a theme object")
    if type(data.get("schema")) is not int or data["schema"] != 1:
        fail(field + ".schema", "expected JSON integer 1")
    identifier = data.get("id")
    if not isinstance(identifier, str) or not ID_PATTERN.fullmatch(identifier):
        fail(field + ".id", "expected 1…48 lowercase ASCII letters, digits or hyphens, beginning with a letter")
    layers = data.get("layers")
    if not isinstance(layers, list) or not 1 <= len(layers) <= 64:
        fail(field + ".layers", "expected 1…64 layers")
    layers = [validate_layer(layer, f"{field}.layers[{i}]") for i, layer in enumerate(layers)]
    if not any(layer["kind"] == "value" and layer["key"] == "speed" for layer in layers):
        fail(field + ".layers", "expected a speed value layer")
    bundle = {
        "schema": 1,
        "id": identifier,
        "title": text(data.get("title"), field + ".title", 1, 40),
        "subtitle": text(data.get("subtitle"), field + ".subtitle", 0, 100),
        "background": color(data.get("background"), field + ".background"),
        "layers": layers,
    }
    if "attribution" in data:
        bundle["attribution"] = validate_attribution(data["attribution"], field + ".attribution")
    return bundle


def encode(data: object, field: str) -> bytes:
    result = (json.dumps(data, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":")) + "\n").encode("utf-8")
    if len(result) > MAX_BYTES:
        fail(field, "generated JSON exceeds 64 KiB")
    return result


def read_sources(directory: Path, platform: str) -> tuple[bytes, dict[str, bytes]]:
    if directory.is_symlink() or not directory.is_dir():
        fail(str(directory), "expected a theme source directory")
    paths = sorted(directory.glob("*.json"))
    if len(paths) > MAX_THEMES:
        fail(str(directory), f"maximum of {MAX_THEMES} themes")
    entries = []
    bundles = {}
    ids = set()
    for path in paths:
        field = str(path)
        data = read_json(path)
        bundle = validate_bundle(data, field)
        identifier = bundle["id"]
        if path.stem != identifier:
            fail(field, f"expected filename {identifier}.json")
        if identifier in ids:
            fail(field, f"duplicate theme ID {identifier!r}")
        ids.add(identifier)
        blob = encode(bundle, field)
        digest = sha256(blob).hexdigest()
        bundles[f"{digest}.json"] = blob
        entries.append({
            "id": identifier, "title": bundle["title"], "subtitle": bundle["subtitle"],
            "platforms": [platform],
            "sha256": digest,
        })
    return encode({"schema": 1, "themes": entries}, "index.json"), bundles


def validate_history(directory: Path, current_names: set[str]) -> None:
    if directory.is_symlink() or (directory.exists() and not directory.is_dir()):
        fail(str(directory), "expected a theme object directory")
    for path in sorted(directory.glob("*.json")):
        if not OBJECT_NAME.fullmatch(path.name) or path.is_symlink():
            fail(str(path), "expected a regular file named <sha256>.json")
        if path.name in current_names:
            continue
        # Clients with a cached older index can still request its immutable objects.
        validate_bundle(read_json(path, digest=path.stem), str(path))


def same_bytes(path: Path, expected: bytes) -> bool:
    if path.is_symlink() or (path.exists() and not path.is_file()):
        fail(str(path), "expected a regular file")
    return path.is_file() and path.stat().st_size == len(expected) and path.read_bytes() == expected


def write_atomically(path: Path, data: bytes) -> None:
    with NamedTemporaryFile(dir=path.parent, delete=False) as file:
        temporary = Path(file.name)
        try:
            file.write(data)
            file.close()
            temporary.chmod(0o644)
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def generate(stores: list[tuple[str, Path, Path]], *, check: bool = False) -> int:
    pending = []
    summaries = []
    for platform, sources, directory in stores:
        index, bundles = read_sources(sources, platform)
        objects = directory / "objects"
        validate_history(objects, set(bundles))
        # Write the catalog after the objects it names have been installed.
        outputs = [(objects / name, data) for name, data in bundles.items()]
        outputs.append((directory / "index.json", index))
        pending.extend((path, data) for path, data in outputs if not same_bytes(path, data))
        summaries.append(f"{platform} {len(bundles)}")

    if check and pending:
        for path, _ in pending:
            print(f"Missing or stale store file: {path}", file=sys.stderr)
        print("Run python3 tools/theme_store.py to regenerate.", file=sys.stderr)
        return 1
    for path, data in pending:
        path.parent.mkdir(parents=True, exist_ok=True)
        write_atomically(path, data)

    state = "is in sync" if check else "generated"
    print(f"Theme store {state} ({', '.join(summaries)} themes).")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--platform", choices=STORE_DIRECTORIES, help="Select one platform. Defaults to both.")
    parser.add_argument("--source-dir", type=Path, help="Override the selected platform's source directory.")
    parser.add_argument("--store-dir", type=Path, help="Override the selected platform's published directory.")
    parser.add_argument("--check", action="store_true", help="Verify generated files without modifying either store.")
    args = parser.parse_args()
    if (args.source_dir or args.store_dir) and not args.platform:
        parser.error("--source-dir and --store-dir require --platform")
    if args.platform:
        stores = [(
            args.platform,
            args.source_dir or SOURCE_ROOT / args.platform,
            args.store_dir or STORE_DIRECTORIES[args.platform],
        )]
    else:
        stores = [(platform, SOURCE_ROOT / platform, output) for platform, output in STORE_DIRECTORIES.items()]
    try:
        return generate(stores, check=args.check)
    except (OSError, ValueError, RecursionError) as error:
        print(f"Theme store validation failed: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
