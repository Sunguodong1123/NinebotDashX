import contextlib
from hashlib import sha256
import io
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
import unittest

from tools.dash_theme_source import THEME_PATH
from tools.sync_dash_theme_store import sync
from tools.theme_store import generate


class ThemeSyncTests(unittest.TestCase):
    def setUp(self):
        temporary = TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name)
        self.upstream = root / "upstream"
        self.sources = self.upstream / THEME_PATH
        self.sources.mkdir(parents=True)
        self.approved = root / "approved"
        self.approved.mkdir()
        for name in ("LICENSE", "NOTICE"):
            for directory in (self.upstream, self.approved):
                (directory / name).write_text(f"Upstream {name} fixture\n", encoding="utf-8")
        self.stores = []
        for platform in ("ios", "android"):
            sources = root / f"{platform}-sources"
            sources.mkdir()
            self.stores.append((platform, sources, root / f"{platform}-store"))

    def swift(self, title, filename, identifier):
        path = self.sources / f"{filename}.swift"
        path.write_text(
            f"""// SPDX-License-Identifier: GPL-3.0-only
// @ninebot-theme
// id: {identifier}
// name: {title}
// subtitle: Retro test
// author: Example
// authorUrl: https://github.com/example
// appearance: dark
// entry: drawTheme

public func drawTheme() {{}}
""", encoding="utf-8")
        return path

    def layout(self, file, background):
        def rect(x, y, w, h):
            return {"rect": [x, y, w, h], "color": "#FFEEDD"}
        file.write_text(json.dumps({
            "schema": 1, "background": background,
            "layers": [
                {"kind": "value", "key": "speed", **rect(150, 101, 235, 100)},
                {"kind": "value", "key": "clock", **rect(33, 320, 120, 35)},
                {"kind": "value", "key": "motorPower", **rect(300, 320, 120, 35)},
                {"kind": "pulse", "period": 1.2, **rect(80, 64, 370, 260)},
            ],
            "anchors": {
                "distance": rect(210, 399, 160, 31), "battery": rect(425, 399, 120, 34),
                "tires": rect(22, 390, 185, 49), "nos": rect(355, 282, 120, 22),
                "navigation": rect(37, 70, 100, 100),
            },
        }), encoding="utf-8")

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.upstream), *args], text=True).strip()

    def tag(self):
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Theme Test", "-c", "user.email=theme-test@example.invalid",
                 "commit", "-qm", "Portable theme fixture")
        self.git("tag", "v9.0.0")
        return self.git("rev-parse", "HEAD")

    def run_sync(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return sync(self.upstream, "v9.0.0", self.stores, self.approved, "2026-12-02")

    def test_maps_readings_and_keeps_platform_catalogs_separate(self):
        theme = self.swift("复古", "RetroTheme", "retro")
        self.layout(theme.with_suffix(".dashx.json"), "#080D12")
        self.layout(theme.with_suffix(".android.dashx.json"), "#222622")
        self.swift("未来", "FutureTheme", "future")
        ios_only = self.swift("风暴", "StormTheme", "storm")
        self.layout(ios_only.with_suffix(".ios.dashx.json"), "#F5F5F5")
        revision = self.tag()

        report = self.run_sync()
        self.assertEqual(report["revision"], revision)
        self.assertEqual([(row["platform"], row["id"]) for row in report["added"]],
                         [("ios", "retro"), ("android", "retro"), ("ios", "storm")])
        self.assertEqual({(row["platform"], row["id"]) for row in report["needs_adaptation"]},
                         {("ios", "future"), ("android", "future"), ("android", "storm")})
        for (platform, _, catalog), background in zip(self.stores, ["#080D12", "#222622"]):
            entries = json.loads((catalog / "index.json").read_bytes())["themes"]
            entry = next(item for item in entries if item["id"] == "retro")
            self.assertEqual(entry["platforms"], [platform])
            data = (catalog / "objects" / f'{entry["sha256"]}.json').read_bytes()
            self.assertEqual(sha256(data).hexdigest(), entry["sha256"])
            bundle = json.loads(data)
            self.assertEqual(bundle["background"], background)
            self.assertEqual({item["key"] for item in bundle["layers"] if item["kind"] == "value"},
                             {"speed", "duration", "power", "distance", "battery"})
            self.assertTrue({"tires", "nos", "navigation", "pulse"} <=
                            {item["kind"] for item in bundle["layers"]})
            self.assertIn(revision, bundle["attribution"]["sourceUrl"])
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(generate(self.stores, check=True), 0)

        self.assertEqual(self.run_sync()["added"], [])

    def test_rejects_incompatible_licenses_and_invalid_layouts(self):
        theme = self.swift("坏数据", "InvalidTheme", "test")
        self.layout(theme.with_suffix(".ios.dashx.json"), "invalid-color")
        self.tag()
        self.assertEqual(len(self.run_sync()["needs_adaptation"]), 2)
        self.assertFalse(any(d.exists() for _, _, d in self.stores))
        (self.approved / "NOTICE").write_text("Changed", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "NOTICE differs"):
            self.run_sync()

    def test_new_vector_sidecar_exports_without_an_app_specific_renderer(self):
        theme = self.swift("云端赛道", "CloudRaceTheme", "cloud-race")
        tint = [235, 240, 248, 1]
        theme.with_suffix(".ios.dashx-v2.json").write_text(json.dumps({
            "schema": 2, "paths": [[["M", 0, 0], ["L", 100, 100], ["Z"]]],
            "background": [], "navigation": True,
            "layers": [
                ["speed", [248, 80, 352, 180], tint, [0] * 10, 91, 113, 1.06, 7, 7],
                ["power", 650, 286, 36, tint, 0],
                ["tires", [154, 396, 280, 24], tint],
                ["nosTrack", 644, 453, 788, 453, 716, 445],
                ["value", "duration", 472, 361, 30, tint, "left", 0, 0, 1, 0],
                ["value", "distance", 472, 408, 30, tint, "left", 0, 0, 1, 0],
            ],
        }), encoding="utf-8")
        self.stores = [(p, sources, directory / "v1") for p, sources, directory in self.stores]
        self.tag()
        report = self.run_sync()
        self.assertEqual([(entry["platform"], entry["schema"]) for entry in report["added"]], [("ios", 2)])
        ios = self.stores[0][2].with_name("v2")
        index = json.loads((ios / "index.json").read_bytes())
        self.assertEqual(index["themes"][0]["id"], "cloud-race")
        self.assertFalse(self.stores[1][2].with_name("v2").exists())
