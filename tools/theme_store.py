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
MAX_VECTOR_BYTES = 2 * 1024 * 1024
MAX_THEMES = 256
ID_PATTERN = re.compile(r"[a-z][a-z0-9-]{0,47}", re.ASCII)
COLOR_PATTERN = re.compile(r"#[0-9A-Fa-f]{6}", re.ASCII)
OBJECT_NAME = re.compile(r"[0-9a-f]{64}\.json", re.ASCII)
KINDS = {"rect", "ellipse", "pulse", "arc", "text", "value", "tires", "nos", "navigation"}
VALUE_KEYS = {
    "speed", "speedUnit", "power", "duration", "distance", "battery", "maxSpeed",
    "averageSpeed", "range", "voltage", "heading",
}
VECTOR_VALUE_KEYS = {"duration", "peak", "peakKm", "distance", "voltage", "loadLabel"}
VECTOR_V3_VALUE_KEYS = {
    "powerSign", "powerNumber", "powerUnit", "powerCaption", "batteryPercent", "range",
    "frontPressure", "frontTemperature", "rearPressure", "rearTemperature",
}
VECTOR_PAINT_OPS = {"paintLinear", "paintRadial", "paintStroke"}
VECTOR_BACKGROUND_OPS = {"rect", "path", "stroke", "circle", "line", "text"}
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


def read_json(path: Path, *, digest: str | None = None, maximum: int = MAX_BYTES) -> object:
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
        data = file.read(maximum + 1)
    if len(data) > maximum:
        fail(str(path), f"exceeds {maximum // 1024} KiB")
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
    schema = data.get("schema")
    if type(schema) is not int or schema not in (1, 2, 3):
        fail(field + ".schema", "expected JSON integer 1, 2 or 3")
    identifier = data.get("id")
    if not isinstance(identifier, str) or not ID_PATTERN.fullmatch(identifier):
        fail(field + ".id", "expected 1…48 lowercase ASCII letters, digits or hyphens, beginning with a letter")
    bundle = {
        "schema": schema,
        "id": identifier,
        "title": text(data.get("title"), field + ".title", 1, 40),
        "subtitle": text(data.get("subtitle"), field + ".subtitle", 0, 100),
    }
    if schema >= 2:
        required = {*bundle, "attribution", "paths", "background", "layers", "navigation"}
        optional = {"navigationFrame"} if schema == 3 else set()
        if not required <= set(data) <= (required | optional):
            fail(field, f"expected version {schema} vector scene fields")
        bundle["attribution"] = validate_attribution(data["attribution"], field + ".attribution")
        validate_vector_scene(data, field)
        bundle.update({key: data[key] for key in ("paths", "background", "layers", "navigation")})
        if "navigationFrame" in data:
            bundle["navigationFrame"] = data["navigationFrame"]
        return bundle
    layers = data.get("layers")
    if not isinstance(layers, list) or not 1 <= len(layers) <= 64:
        fail(field + ".layers", "expected 1…64 layers")
    layers = [validate_layer(layer, f"{field}.layers[{i}]") for i, layer in enumerate(layers)]
    if not any(layer["kind"] == "value" and layer["key"] == "speed" for layer in layers):
        fail(field + ".layers", "expected a speed value layer")
    bundle["background"] = color(data.get("background"), field + ".background")
    bundle["layers"] = layers
    if "attribution" in data:
        bundle["attribution"] = validate_attribution(data["attribution"], field + ".attribution")
    return bundle


def validate_vector_scene(data: dict, field: str) -> None:
    paths = data["paths"]
    if not isinstance(paths, list) or not 1 <= len(paths) <= 160:
        fail(field + ".paths", "expected 1…160 paths")
    if not all(isinstance(path, list) and path for path in paths):
        fail(field + ".paths", "expected non-empty path arrays")
    if sum(map(len, paths)) > 30_000:
        fail(field + ".paths", "maximum of 30,000 path commands")
    path_lengths = {"M": 3, "L": 3, "Q": 5, "Z": 1}
    for path_index, path in enumerate(paths):
        location = f"{field}.paths[{path_index}]"
        if not path[0] or not isinstance(path[0], list) or path[0][0] != "M":
            fail(location, "a path must start with M")
        needs_move = False
        for command in path:
            if not isinstance(command, list) or not command or not isinstance(command[0], str):
                fail(location, "expected a path command array")
            opcode = command[0]
            if len(command) != path_lengths.get(opcode):
                fail(location, "invalid path opcode or argument count")
            if needs_move and opcode != "M":
                fail(location, "a new contour must start with M after Z")
            for coordinate in command[1:]:
                number(coordinate, location, -4096, 4096)
            needs_move = data["schema"] == 3 and opcode == "Z"

    background, layers = data["background"], data["layers"]
    if not isinstance(background, list) or not isinstance(layers, list) or not layers:
        fail(field, "expected ordered background and layer lists")
    if len(background) + len(layers) > 180:
        fail(field, "maximum of 180 drawing commands")
    if type(data["navigation"]) is not bool:
        fail(field + ".navigation", "expected a boolean")
    if "navigationFrame" in data:
        nav_field = field + ".navigationFrame"
        frame = data["navigationFrame"]
        if not data["navigation"] or not isinstance(frame, list) or len(frame) != 4:
            fail(nav_field, "expected [x, y, width, height] with navigation enabled")
        x = number(frame[0], nav_field, 0, 848)
        y = number(frame[1], nav_field, 48, 480)
        width = number(frame[2], nav_field, 0, 848)
        height = number(frame[3], nav_field, 0, 480)
        if width == 0 or height == 0 or x + width > 848 or y + height > 480:
            fail(nav_field, "expected a positive area below the status row and inside 848×480")
    path_cost = 0
    for group, commands in (("background", background), ("layers", layers)):
        for index, command in enumerate(commands):
            validate_vector_command(command, f"{field}.{group}[{index}]", len(paths),
                                    background=group == "background", schema=data["schema"])
            opcode = command[0]
            if opcode in {"path", "stroke"} | VECTOR_PAINT_OPS:
                path_cost += len(paths[command[1]])
            elif opcode == "portrait":
                path_cost += sum(len(paths[ink[0]]) for ink in command[2])
            elif opcode == "speed":
                path_cost += 4 * max(len(paths[digit]) for digit in command[3])
    if path_cost > 60_000:
        fail(field, "maximum of 60,000 path instructions per frame")
    if not any(command[0] == "speed" for command in layers):
        fail(field + ".layers", "expected a speed command")


def validate_vector_command(command: object, field: str, path_count: int, *, background: bool, schema: int = 2) -> None:
    counts = {
        "rect": (3,), "path": (3, 4), "stroke": (4,), "circle": (5,), "line": (7, 8),
        "text": (8,), "value": (11,), "speed": (9,), "power": (6,), "portrait": (3,),
        "tires": (3,), "nosTrack": (7,), "nosArc": (8,),
    }
    background_ops = VECTOR_BACKGROUND_OPS
    value_keys = VECTOR_VALUE_KEYS
    if schema == 3:
        counts.update(value=(11, 12), paintLinear=(7,), paintRadial=(7,), paintStroke=(4,),
                      nosBar=(7,), batteryBar=(4,))
        background_ops = background_ops | VECTOR_PAINT_OPS
        value_keys = value_keys | VECTOR_V3_VALUE_KEYS
    if not isinstance(command, list) or not command or not isinstance(command[0], str):
        fail(field, "expected a drawing command array")
    op, *args = command
    if len(command) not in counts.get(op, ()):
        fail(field, "invalid drawing opcode or argument count")
    if background and op not in background_ops:
        fail(field, "live widgets belong in layers")

    def limit(value, minimum, maximum):
        return number(value, field, minimum, maximum)

    def coords(values):
        for value in values:
            limit(value, -4096, 4096)

    def positive(value, maximum):
        limit(value, 0, maximum)
        if value == 0:
            fail(field, "size must be positive")

    def ink(value):
        if not isinstance(value, list) or len(value) != 4:
            fail(field, "expected RGBA")
        for channel in value[:3]:
            limit(channel, 0, 255)
        limit(value[3], 0, 1)

    def palette(value):
        if not isinstance(value, list) or len(value) != 3:
            fail(field, "expected normal, regenerative and NOS colors")
        for state_color in value:
            ink(state_color)

    def gradient_stops(value):
        if not isinstance(value, list) or not 2 <= len(value) <= 8:
            fail(field, "expected 2…8 gradient stops")
        previous = -1
        for index, stop in enumerate(value):
            if not isinstance(stop, list) or len(stop) != 2:
                fail(field, "expected a gradient location and palette")
            location = limit(stop[0], 0, 1)
            if location <= previous or (index == 0 and location != 0):
                fail(field, "gradient stops must increase strictly from 0 to 1")
            palette(stop[1])
            previous = location
        if previous != 1:
            fail(field, "gradient stops must increase strictly from 0 to 1")

    def box(value):
        if not isinstance(value, list) or len(value) != 4:
            fail(field, "expected a rectangle")
        coords(value[:2])
        for dimension in value[2:]:
            positive(dimension, 4096)

    def path_index(value):
        if type(value) is not int or not 0 <= value < path_count:
            fail(field, "path reference is out of range")

    def meter(value):
        if not isinstance(value, list) or len(value) != 3 or background:
            fail(field, "invalid meter modifier")
        choice(value[0], field, {"drive", "regen"})
        limit(value[1], 0, 1)
        ink(value[2])

    if op in {"rect", "tires"}:
        box(args[0])
        ink(args[1])
    elif op in {"path", "stroke"}:
        path_index(args[0])
        ink(args[1])
        if op == "stroke":
            positive(args[2], 256)
        elif len(args) == 3:
            meter(args[2])
    elif op == "circle":
        coords(args[:2])
        positive(args[2], 4096)
        ink(args[3])
    elif op == "line":
        coords(args[:4])
        positive(args[4], 256)
        ink(args[5])
        if len(args) == 7:
            meter(args[6])
    elif op in {"text", "value"}:
        if op == "text":
            label = text(args[0], field, 0, 80)
            if label and not label.isprintable():
                fail(field, "expected printable text")
        else:
            choice(args[0], field, value_keys)
            limit(args[7], 0, 4096)
            limit(args[8], 0.001, 4)
            limit(args[9], 0, 4)
            if len(args) == 11:
                limit(args[10], -480, 480)
        coords(args[1:3])
        positive(args[3], 256)
        ink(args[4])
        choice(args[5], field, {"left", "center", "right"})
        limit(args[6], -1, 1)
    elif op == "speed":
        box(args[0])
        ink(args[1])
        if not isinstance(args[2], list) or len(args[2]) != 10:
            fail(field, "expected ten digit paths")
        for glyph in args[2]:
            path_index(glyph)
        positive(args[3], 1024)
        positive(args[4], 1024)
        limit(args[5], 0.01, 4)
        for gap in args[6:]:
            limit(gap, -256, 256)
    elif op == "power":
        coords(args[:2])
        positive(args[2], 256)
        ink(args[3])
        limit(args[4], -1, 1)
    elif op == "portrait":
        coords(args[:1])
        if not isinstance(args[1], list) or not 1 <= len(args[1]) <= 64:
            fail(field, "expected 1…64 portrait layers")
        for layer in args[1]:
            if not isinstance(layer, list) or len(layer) != 2:
                fail(field, "invalid portrait layer")
            path_index(layer[0])
            ink(layer[1])
    elif op == "nosTrack":
        coords(args)
    elif op == "nosArc":
        coords(args[:2] + args[5:])
        positive(args[2], 4096)
        start, end = (limit(angle, -720, 720) for angle in args[3:5])
        if schema == 3 and not 0 < end - start <= 360:
            fail(field, "expected a positive NOS arc sweep of at most 360 degrees")
    elif op == "nosBar":
        box(args[0])
        coords(args[1:3])
        positive(args[3], 256)
        ink(args[4])
        ink(args[5])
    elif op == "batteryBar":
        box(args[0])
        ink(args[1])
        ink(args[2])
    elif op == "paintStroke":
        path_index(args[0])
        positive(args[1], 256)
        palette(args[2])
    elif op in {"paintLinear", "paintRadial"}:
        path_index(args[0])
        coords(args[1:3])
        if op == "paintLinear":
            coords(args[3:5])
            if args[1:3] == args[3:5]:
                fail(field, "linear gradient endpoints must differ")
        else:
            for radius in args[3:5]:
                positive(radius, 4096)
        gradient_stops(args[5])


def encode(data: object, field: str, *, maximum: int = MAX_BYTES) -> bytes:
    result = (json.dumps(data, ensure_ascii=False, allow_nan=False, sort_keys=True, separators=(",", ":")) + "\n").encode("utf-8")
    if len(result) > maximum:
        fail(field, f"generated JSON exceeds {maximum // 1024} KiB")
    return result


def read_sources(directory: Path, platform: str, *, schema: int = 1) -> tuple[list[dict], dict[str, bytes]]:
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
        maximum = MAX_VECTOR_BYTES if schema > 1 else MAX_BYTES
        data = read_json(path, maximum=maximum)
        bundle = validate_bundle(data, field)
        if bundle["schema"] != schema:
            fail(field, "theme schema does not match its source directory")
        identifier = bundle["id"]
        if path.stem != identifier:
            fail(field, f"expected filename {identifier}.json")
        if identifier in ids:
            fail(field, f"duplicate theme ID {identifier!r}")
        ids.add(identifier)
        blob = encode(bundle, field, maximum=maximum)
        digest = sha256(blob).hexdigest()
        bundles[f"{digest}.json"] = blob
        entries.append({
            "id": identifier, "title": bundle["title"], "subtitle": bundle["subtitle"],
            "platforms": [platform],
            "sha256": digest,
        })
        if schema > 1:
            entries[-1]["schema"] = schema
    return entries, bundles


def validate_history(directory: Path, current_names: set[str], *, schema: int = 1) -> None:
    if directory.is_symlink() or (directory.exists() and not directory.is_dir()):
        fail(str(directory), "expected a theme object directory")
    for path in sorted(directory.glob("*.json")):
        if not OBJECT_NAME.fullmatch(path.name) or path.is_symlink():
            fail(str(path), "expected a regular file named <sha256>.json")
        if path.name in current_names:
            continue
        # Clients with a cached older index can still request its immutable objects.
        previous = validate_bundle(read_json(path, digest=path.stem,
                                           maximum=MAX_VECTOR_BYTES if schema > 1 else MAX_BYTES), str(path))
        if previous["schema"] > schema:
            fail(str(path), "historical object requires a newer catalog version")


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
        entries, bundles = read_sources(sources, platform)
        editions = [(directory, 1, entries, bundles)]
        for version, folder in ((2, "vector"), (3, "vector-v3")):
            vector_sources = sources / folder
            if not (vector_sources.exists() or vector_sources.is_symlink()):
                continue
            vector_entries, vector_bundles = read_sources(vector_sources, platform, schema=version)
            if version == 3:
                entries_by_id = {entry["id"]: entry for entry in entries}
                entries_by_id.update((entry["id"], entry) for entry in vector_entries)
                entries = list(entries_by_id.values())
            else:
                entries = entries + vector_entries
            bundles = {**bundles, **vector_bundles}
            if len(entries) > MAX_THEMES or len({entry["id"] for entry in entries}) != len(entries):
                fail(str(sources), "combined catalog exceeds the theme limit or has duplicate IDs")
            editions.append((directory.with_name(f"v{version}"), version, entries, bundles))
        for store, schema, catalog, objects_to_write in editions:
            objects = store / "objects"
            validate_history(objects, set(objects_to_write), schema=schema)
            index = store / "index.json"
            # Write the catalog after the objects it names have been installed.
            outputs = [(objects / name, data) for name, data in objects_to_write.items()]
            outputs.append((index, encode({"schema": schema, "themes": catalog}, str(index))))
            pending.extend((path, data) for path, data in outputs if not same_bytes(path, data))
            summaries.append(f"{platform} v{schema} {len(catalog)}")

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
