from dataclasses import replace
from hashlib import sha256
import os
from pathlib import Path
import re
import unittest

from tools.dash_theme_source import UpstreamTheme, discover_themes
from tools.export_dash_vector_theme import (
    APPROVED_SOURCES,
    PINNED_REVISION,
    SOURCE_DIRECTORY,
    contours,
    export_theme,
    stardust,
)


def swift_path(contour: str, scale: float) -> list[list]:
    """Reference the upstream character-by-character contour semantics."""
    result = []
    number, sign = 0, 1
    x = 0.0
    control = None
    next_control = False
    for character in contour + " ":
        if character == "Q":
            next_control = True
        elif character == "-":
            sign = -1
        elif character == ",":
            x = number * sign * scale
            number, sign = 0, 1
        elif character == " ":
            y = number * sign * scale
            if not result:
                result.append(["M", x, y])
            elif next_control:
                control = (x, y)
                next_control = False
            elif control is not None:
                result.append(["Q", *control, x, y])
                control = None
            else:
                result.append(["L", x, y])
            number, sign = 0, 1
        else:
            number = number * 10 + int(character)
    return [*result, ["Z"]]


class VectorThemeExportTests(unittest.TestCase):
    def test_decode_closed_quadratic_contours_at_original_scale(self):
        self.assertEqual(
            contours(["-2,4 Q5,-6 8,11 2,3", "10,20 30,40"], 0.5),
            [
                ["M", -1, 2], ["Q", 2.5, -3, 4, 5.5], ["L", 1, 1.5], ["Z"],
                ["M", 5, 10], ["L", 15, 20], ["Z"],
            ],
        )

    def test_unknown_recipe_returns_none_and_changed_known_source_is_rejected(self):
        unreviewed = UpstreamTheme(
            id="windline",
            source_id="windline",
            name="风切线",
            subtitle="",
            short_tag="",
            author="cixiangtao",
            author_url="https://github.com/cixiangtao",
            appearance="dark",
            entry="drawWindlineTheme",
            brands=(),
            screens=(),
            navigation=True,
            source="import Foundation\n",
            relative_path=f"{SOURCE_DIRECTORY}/WindlineTheme.swift",
        )
        self.assertIsNone(export_theme(replace(unreviewed, id="unreviewed"), PINNED_REVISION))
        with self.assertRaisesRegex(ValueError, "needs export adaptation"):
            export_theme(unreviewed, PINNED_REVISION)

    def test_star_field_preserves_seeded_shapes_and_sparkle_count(self):
        shapes = stardust(3511, 36, 1.12)
        diamonds = [command for command in shapes if command == ["Z"]]
        self.assertEqual(len(diamonds), 36 + 6)
        self.assertEqual(len(shapes), 36 * 5 + 6 * 9)
        state_x = (3511 * 241 + 853) % 65521
        state_y = (state_x * 241 + 853) % 65521
        x = state_x / 65521 * 848
        y = state_y / 65521 * 480
        radius = 1.12 * 0.76
        self.assertEqual(shapes[:5], [
            ["M", x - radius, y],
            ["L", x, y - radius],
            ["L", x + radius, y],
            ["L", x, y + radius],
            ["Z"],
        ])


class PinnedSwiftVectorExportTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        checkout = os.environ.get("DASHX_VECTOR_TEST_UPSTREAM")
        if not checkout:
            raise unittest.SkipTest("DASHX_VECTOR_TEST_UPSTREAM must point to a checked-out NinebotDash")
        upstream_themes, _ = discover_themes(Path(checkout))
        cls.themes = {
            theme.id: theme for theme in upstream_themes
            if theme.id in APPROVED_SOURCES
            and sha256(theme.source.encode("utf-8")).hexdigest() == APPROVED_SOURCES[theme.id][1]
        }
        if not cls.themes:
            raise unittest.SkipTest("checkout contains no source matching an approved vector export recipe")

    def test_original_author_ink_and_main_speed_glyphs(self):
        groups = {
            "windline": ("wind", ("Portrait",), 24, 558),
            "orbitalpost": ("orbit", ("Portrait", "Dial", "Nebula"), 25, 595),
        }
        for theme_id, theme in self.themes.items():
            with self.subTest(theme=theme_id):
                bundle = export_theme(theme, PINNED_REVISION)
                prefix, labels, ink_count, shift = groups[theme_id]
                for contour in re.findall(r'"([0-9,-]+(?: Q?[0-9,-]+)+)"', theme.source):
                    for scale in (0.5, 1):
                        self.assertEqual(contours([contour], scale), swift_path(contour, scale))
                speed = next(op for op in bundle["layers"] if op[0] == "speed")
                glyphs = theme.source.split(f"private let {prefix}Digits = [\n")[1].split("\n]")[0]
                outline_literals = re.findall(rf"{prefix}Path\(\[([^\]]+)\]\)", glyphs)
                self.assertEqual(len(outline_literals), 10)
                for index, commands in zip(speed[3], outline_literals):
                    expected = [
                        op for contour in re.findall(r'"([^"]+)"', commands)
                        for op in swift_path(contour, 1)
                    ]
                    self.assertEqual(bundle["paths"][index], expected)
                portrait = next(op for op in bundle["layers"] if op[0] == "portrait")
                self.assertEqual(portrait[1], shift)
                self.assertEqual(len(portrait[2]), ink_count)
                for label in labels:
                    source_art = theme.source.split(f"private let {prefix}{label} = [\n")[1].split("\n]")[0]
                    parts = re.findall(r"(\w+Ink[0-9]+)\(\)", source_art)
                    if label == "Portrait":
                        paints = portrait[2]
                    elif label == "Dial":
                        paints = [op[1:3] for op in bundle["layers"][: len(parts)]]
                    else:
                        paints = [op[1:3] for op in bundle["background"][1 : 1 + len(parts)]]
                    self.assertEqual(len(parts), len(paints))
                    for part, (index, rgba) in zip(parts, paints):
                        ink = theme.source.split(f"private func {part}()")[1].split("\n}")[0]
                        points = ink.split("let contours = [")[1].split("]")[0]
                        color = re.search(r"return \w+Ink\(rgba\(([^)]+)\), contours(, 0\.5)?\)", ink)
                        scale = 0.5 if color[2] else 1
                        self.assertEqual(rgba, [*(int(float(value)) for value in color[1].split(",")), 1])
                        self.assertEqual(bundle["paths"][index], [
                            op for contour in re.findall(r'"([^"]+)"', points)
                            for op in swift_path(contour, scale)
                        ])
                self.assertEqual(bundle, export_theme(theme, "0" * 40))
                self.assertTrue(bundle["navigation"])
                self.assertEqual(bundle["attribution"]["author"], theme.author)
                self.assertEqual(bundle["attribution"]["authorUrl"], theme.author_url)

    def test_live_reading_layout_and_nos(self):
        expected = {
            "windline": (
                [268, 94, 327, 161], [91, 113, 1.06, 7, 7],
                ["nosTrack", 642, 459, 786, 459, 714, 445], [202, 455, 366, 20],
            ),
            "orbitalpost": (
                [288, 156, 228, 128], [84, 90, 1, 5, 10],
                ["nosArc", 403, 239, 185, 53, 110, 420, 437], [202, 447, 366, 20],
            ),
        }
        for theme_id, theme in self.themes.items():
            with self.subTest(theme=theme_id):
                bundle = export_theme(theme, PINNED_REVISION)
                layers = bundle["layers"]
                speed_box, sizing, nos, tires = expected[theme_id]
                speed = next(op for op in layers if op[0] == "speed")
                self.assertEqual(speed[1], speed_box)
                self.assertEqual(speed[4:], sizing)
                self.assertIn(nos, layers)
                self.assertEqual(next(op for op in layers if op[0] == "tires")[1], tires)
                self.assertEqual(sum(op[0] == "power" for op in layers), 1)
                self.assertTrue({"duration", "voltage", "distance", "loadLabel"} <= {
                    op[1] for op in layers if op[0] == "value"
                })
                if theme_id == "windline":
                    output = [op[-1] for op in layers if op[0] == "path" and len(op) == 4]
                    recovery = [op[-1] for op in layers if op[0] == "line" and len(op) == 8]
                    self.assertEqual(output, [["drive", i / 18, [255, 195, 32, 1]] for i in range(18)])
                    self.assertEqual(recovery, [["regen", i / 8, [155, 216, 245, 1]] for i in range(8)])
                    road = bundle["paths"][layers[0][1]]
                    edge = bundle["paths"][layers[1][1]]
                    self.assertEqual(road[0], ["M", 0, 377])
                    self.assertEqual([op[0] for op in road], ["M", *(["Q"] * 6), "Z"])
                    self.assertEqual(edge, road[:4])
                    self.assertEqual(edge[-1], ["Q", 423, 364, 524, 283])
                else:
                    self.assertEqual(len(bundle["background"]), 12)
                    expected_contours = [650, 140, 36 + 6]
                    for layer, count in zip(bundle["background"][-3:], expected_contours):
                        self.assertEqual(bundle["paths"][layer[1]].count(["Z"]), count)
                    curve = next(op for op in layers if op[0] == "stroke")
                    self.assertEqual(bundle["paths"][curve[1]], [
                        ["M", 380, 305], ["Q", 342, 307, 314, 324],
                        ["M", 455, 305], ["Q", 498, 310, 524, 327],
                    ])
