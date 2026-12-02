"""Export reviewed NinebotDash Swift themes to the DashX vector store format.

The exporter reads pinned drawing data and never executes upstream Swift.
"""

from __future__ import annotations

from hashlib import sha256
import re
from urllib.parse import quote

from .dash_theme_source import UpstreamTheme

PINNED_REVISION = "9b8a36509cca0add9ea7f2a4bd82b7db47c0af51"
MODIFIED = "2026-12-03"
SOURCE_DIRECTORY = "Sources/NinebotDashCore/Themes/Community"
APPROVED_SOURCES = {
    "windline": ("WindlineTheme.swift", "69a7d5c6befb0e48878ebeaa5aa2c19e8a9b3e99147a03025c83fd399affc37c"),
    "orbitalpost": ("OrbitalPostTheme.swift", "c3ade46c3d92c7ba749e15b11344d35291d6f7a2b35797251951d82ce4fe948a"),
}


def require(pattern: str, source: str, name: str) -> re.Match[str]:
    match = re.search(pattern, source, re.MULTILINE | re.DOTALL)
    if match is None:
        raise ValueError(f"missing expected drawing data for {name}")
    return match


def contours(literals: list[str], scale: float = 1) -> list[list]:
    """Decode the upstream closed contour format, including quadratic curves."""
    path = []
    for contour in literals:
        points = iter(contour.split())
        first = next(points, None)
        if first is None:
            raise ValueError("empty Swift contour")
        path.append(["M", *point(first, scale)])
        for token in points:
            if token.startswith("Q"):
                control = point(token[1:], scale)
                end = next(points, None)
                if end is None:
                    raise ValueError("quadratic Swift contour command has no endpoint")
                path.append(["Q", *control, *point(end, scale)])
            else:
                path.append(["L", *point(token, scale)])
        path.append(["Z"])
    return path


def point(pair: str, scale: float) -> list[int | float]:
    coords = pair.split(",")
    if len(coords) != 2:
        raise ValueError("expected an x,y pair in Swift contour")
    # Path coordinate literals are integers and the artwork inks use half-scale.
    return [int(coord) * scale for coord in coords]


def rgb(red: float, green: float, blue: float) -> list[int | float]:
    return [int(red), int(green), int(blue), 1]


def swift_color(components: str) -> list[int | float]:
    red, green, blue = (float(component) for component in components.split(","))
    return rgb(red, green, blue)


def literals(source: str) -> list[str]:
    return re.findall(r'"([^"]*)"', source)


class SwiftDrawing:
    def __init__(self, source: str, prefix: str):
        self.source = source
        self.prefix = prefix
        self.paths: list[list[list]] = []

    def path(self, commands: list[list]) -> int:
        index = len(self.paths)
        self.paths.append(commands)
        return index

    def palette(self, name: str) -> list[int | float]:
        components = require(
            rf"^private let {self.prefix}{name} = rgba\(([^()]*)\)$",
            self.source, name,
        )[1]
        return swift_color(components)

    def art(self, group: str, count: int) -> list[list]:
        name = self.prefix + group
        order = require(rf"^private let {name} = \[\n(.*?)^\]", self.source, name)[1]
        inks = re.findall(rf"({name}Ink[0-9]+)\(\)", order)
        if len(inks) != count or len(inks) != len(set(inks)):
            raise ValueError(f"unexpected drawing order for {name}")

        pieces = []
        for ink in inks:
            section = require(
                rf"^private func {ink}\(\) -> \w+ \{{\n(.*?)^\}}",
                self.source, ink,
            )[1]
            outline = require(r"let contours = \[(.*?)\]", section, ink)[1]
            fill = require(
                rf"return {self.prefix}Ink\(rgba\(([^()]*)\), contours(?:, ([0-9.]+))?\)",
                section, ink,
            )
            scale = float(fill[2]) if fill[2] else 1
            pieces.append([self.path(contours(literals(outline), scale)), swift_color(fill[1])])
        return pieces

    def path_array(self, label: str, count: int) -> list[int]:
        name = self.prefix + label
        section = require(rf"^private let {name} = \[\n(.*?)^\]", self.source, name)[1]
        outlines = re.findall(rf"{self.prefix}Path\(\[([^\]]*)\]\)", section)
        if len(outlines) != count:
            raise ValueError(f"unexpected drawing count for {name}")
        return [self.path(contours(literals(outline))) for outline in outlines]

    def named_path(self, label: str) -> int:
        name = self.prefix + label
        outline = require(
            rf"^private let {name} = {self.prefix}Path\(\[([^\]]*)\]\)$",
            self.source, name,
        )[1]
        return self.path(contours(literals(outline)))

    def drawn_path(self, function: str, name: str) -> int:
        function = self.prefix + function
        section = require(rf"^private func {function}\(.*?\{{\n(.*?)^\}}", self.source, function)[1]
        operations = {"moveTo": "M", "lineTo": "L", "quadTo": "Q", "close": "Z"}
        calls = re.findall(rf"^\s*{name}\.(moveTo|lineTo|quadTo|close)\(([^()]*)\)", section, re.MULTILINE)
        if not calls:
            raise ValueError(f"missing Swift path {function}.{name}")
        return self.path([
            [operations[operation], *(float(coord) for coord in args.split(",") if coord)]
            for operation, args in calls
        ])

    def stars(self, label: str) -> int:
        name = self.prefix + label
        match = require(
            rf"^private let {name} = {self.prefix}StarDust\(([0-9]+), ([0-9]+), ([0-9.]+)\)$",
            self.source, name,
        )
        return self.path(stardust(int(match[1]), int(match[2]), float(match[3])))


# Geometry and ordering mirror the original drawings by cixiangtao, GPL-3.0-only.
def stardust(seed: int, count: int, radius: float) -> list[list]:
    path = []
    state = seed
    for index in range(count):
        state = (state * 241 + 853) % 65521
        x = state / 65521 * 848
        state = (state * 241 + 853) % 65521
        y = state / 65521 * 480
        r = radius * (0.76 + index % 5 * 0.12)
        path.extend([
            ["M", x - r, y], ["L", x, y - r],
            ["L", x + r, y], ["L", x, y + r], ["Z"],
        ])
        if radius > 1 and index % 7 == 0:
            path.extend([
                ["M", x - r * 4, y],
                ["L", x - 0.4, y - 0.4], ["L", x, y - 4.5 * r],
                ["L", x + 0.4, y - 0.4], ["L", x + r * 4, y],
                ["L", x + 0.4, y + 0.4], ["L", x, y + 4.5 * r],
                ["L", x - 0.4, y + 0.4], ["Z"],
            ])
    return path


def windline(drawing: SwiftDrawing) -> tuple[list[list], list[list]]:
    cream = drawing.palette("Cream")
    red = drawing.palette("Red")
    blue = drawing.palette("Blue")
    skew = 0.20
    portrait = drawing.art("Portrait", 24)
    digits = drawing.path_array("Digits", 10)
    ribbons = drawing.path_array("Ribbons", 4)

    layers = [
        ["path", drawing.drawn_path("Circuit", "road"), rgb(22, 35, 57)],
        ["stroke", drawing.drawn_path("Circuit", "edge"), rgb(48, 65, 86), 2],
        *[
            ["path", path, fill]
            for path, fill in zip(ribbons, (blue, red, rgb(33, 57, 119), cream))
        ],
        ["portrait", 558, portrait],
        ["speed", [268, 94, 327, 161], cream, digits, 91, 113, 1.06, 7, 7],
        ["text", "km/h", 577, 272, 26, cream, "right", skew],
        ["stroke", drawing.drawn_path("Meter", "frame"), red, 3],
    ]

    for tick in range(18):
        x = 327 + tick * 13
        height = 4.5 + tick * 1.65
        width = 3 + tick * 0.32
        slant = height * 0.58
        path = drawing.path([
            ["M", x, 347], ["L", x + width, 347],
            ["L", x + slant + width, 347 - height], ["L", x + slant, 347 - height], ["Z"],
        ])
        layers.append(["path", path, rgb(141, 76, 18), ["drive", tick / 18, rgb(255, 195, 32)]])

    for tick in range(8):
        x = 299 - tick * 11
        layers.append(["line", x, 347, x + 4, 340, 2, rgb(30, 43, 56), ["regen", tick / 8, blue]])

    layers.extend([
        ["line", 312, 342, 312, 356, 2, cream],
        ["text", "0", 312, 365, 13, cream, "center", skew],
        ["value", "loadLabel", 617, 326, 17, blue, "center", skew, 0, 1, 0],
        ["power", 740, 325, 38, red, skew],
    ])

    for x, label, value, width in [
        (28, "本次极速", "peakKm", 188),
        (263, "骑行时长", "duration", 145),
        (459, "单程", "distance", 152),
    ]:
        layers.extend([
            ["text", label, x + 2, 403, 16, blue, "left", skew],
            ["value", value, x, 432, 36, cream, "left", skew, width, 0.61, 0.22],
        ])

    layers.extend([
        ["line", 228, 441, 245, 405, 1.5, cream],
        ["line", 419, 441, 436, 405, 1.5, cream],
        ["value", "voltage", 30, 465, 15, blue, "left", skew, 0, 1, 0],
        ["nosTrack", 642, 459, 786, 459, 714, 445],
        ["tires", [202, 455, 366, 20], blue],
    ])
    return [], layers


def orbitalpost(drawing: SwiftDrawing) -> tuple[list[list], list[list]]:
    cream = drawing.palette("Cream")
    lilac = drawing.palette("Lilac")
    gold = drawing.palette("Gold")
    lime = drawing.palette("Lime")
    skew = 0.11

    background = [
        ["rect", [0, 0, 848, 480], rgb(3, 10, 25)],
        *[["path", path, color] for path, color in drawing.art("Nebula", 8)],
        ["path", drawing.stars("Dust"), rgb(81, 91, 136)],
        ["path", drawing.stars("Pins"), rgb(157, 157, 204)],
        ["path", drawing.stars("Bright"), rgb(254, 220, 182)],
    ]

    layers = [
        *[["path", path, color] for path, color in drawing.art("Dial", 7)],
        ["portrait", 595, drawing.art("Portrait", 25)],
        ["speed", [288, 156, 228, 128], cream, drawing.path_array("Digits", 10), 84, 90, 1, 5, 10],
        ["text", "km/h", 520, 251, 30, lilac, "left", skew],
        ["stroke", drawing.drawn_path("Arrows", "path"), gold, 2],
        ["path", drawing.drawn_path("Arrows", "arrows"), gold],
        ["value", "loadLabel", 419, 307, 21, lilac, "center", skew, 0, 1, 0],
        ["power", 420, 349, 49, lime, skew],
        ["text", "骑行时长", 79, 374, 19, lilac, "left", skew],
        ["value", "duration", 76, 409, 43, lime, "left", skew, 137, 0.62, 0],
        *[["circle", 216 + i * 8.2, 427 - i * i * 0.6, 1.7 + i * 0.13, lilac] for i in range(5)],
        ["path", drawing.named_path("Mail"), gold],
        ["path", drawing.named_path("Seam"), rgb(50, 35, 70)],
        ["text", "本次极速", 606, 295, 19, lilac, "left", skew],
        ["value", "peak", 620, 331, 48, lime, "left", skew, 129, 0.64, 0],
        ["text", "km/h", 802, 335, 23, lilac, "right", skew],
        ["path", drawing.named_path("Divider"), lilac],
        ["path", drawing.named_path("Spark"), lime],
        ["text", "单程", 607, 373, 13.5, lilac, "left", skew],
        ["value", "distance", 606, 393, 24, lime, "left", skew, 0, 1, 0],
        ["value", "voltage", 79, 457, 15, lilac, "left", skew, 0, 1, 0],
        ["nosArc", 403, 239, 185, 53, 110, 420, 437],
        ["tires", [202, 447, 366, 20], lilac],
    ]
    return background, layers


def export_theme(theme: UpstreamTheme, revision: str) -> dict | None:
    """Return a verified vector bundle, or None when no exporter matches the ID."""
    approved = APPROVED_SOURCES.get(theme.id)
    if approved is None:
        return None
    if not re.fullmatch(r"[0-9a-f]{40}", revision):
        raise ValueError("expected a Git commit hash for the upstream drawing")

    filename, expected_digest = approved
    expected_path = f"{SOURCE_DIRECTORY}/{filename}"
    digest = sha256(theme.source.encode("utf-8")).hexdigest()
    if theme.relative_path != expected_path or digest != expected_digest:
        raise ValueError(f"upstream {theme.id} drawing changed and needs export adaptation")

    if theme.id == "windline":
        drawing = SwiftDrawing(theme.source, "wind")
        background, layers = windline(drawing)
    else:
        drawing = SwiftDrawing(theme.source, "orbit")
        background, layers = orbitalpost(drawing)

    # Identical approved source bytes from subsequent tags retain the same digest.
    source_url = f"https://github.com/zyfzsi/NinebotDash/blob/{PINNED_REVISION}/{quote(expected_path, safe='/')}"
    return {
        "schema": 2,
        "id": theme.id,
        "title": theme.name,
        "subtitle": theme.short_tag or theme.subtitle[:100],
        "paths": drawing.paths,
        "background": background,
        "layers": layers,
        "navigation": True,
        "attribution": {
            "author": theme.author,
            "authorUrl": theme.author_url,
            "sourceUrl": source_url,
            "modified": MODIFIED,
        },
    }
