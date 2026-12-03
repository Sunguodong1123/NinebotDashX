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
            self.stores.append((platform, sources, root / f"{platform}-store" / "v1"))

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

    def vector_layout(self, filename, *, schema=2, frame=None, without=()):
        tint = [235, 240, 248, 1]

        def value(key):
            return ["value", key, 472, 361, 30, tint, "left", 0, 0, 1, 0]

        widgets = [
            ["power", 650, 286, 36, tint, 0],
            ["tires", [154, 396, 280, 24], tint],
            ["nosTrack", 644, 453, 788, 453, 716, 445],
        ]
        if schema == 3:
            widgets = [value(key) for key in (
                "powerSign", "powerNumber", "powerUnit",
                "frontPressure", "frontTemperature", "rearPressure", "rearTemperature",
            ) if key not in without]
            widgets.append(["nosBar", [644, 450, 144, 8], 716, 445, 15, tint, tint])
        scene = {
            "schema": schema, "paths": [[["M", 0, 0], ["L", 100, 100], ["Z"]]],
            "background": [], "navigation": True,
            "layers": [
                ["speed", [248, 80, 352, 180], tint, [0] * 10, 91, 113, 1.06, 7, 7],
                *widgets, value("duration"), value("distance"),
            ],
        }
        if frame is not None:
            scene["navigationFrame"] = frame
        filename.write_text(json.dumps(scene), encoding="utf-8")
        return scene

    def catalog(self, platform, version):
        directory = next(store for runtime, _, store in self.stores if runtime == platform)
        return directory.with_name(f"v{version}")

    def stored_bundle(self, platform, version, identifier):
        catalog = self.catalog(platform, version)
        entries = json.loads((catalog / "index.json").read_bytes())["themes"]
        entry = next(item for item in entries if item["id"] == identifier)
        data = (catalog / "objects" / f'{entry["sha256"]}.json').read_bytes()
        self.assertEqual(sha256(data).hexdigest(), entry["sha256"])
        return json.loads(data)

    def git(self, *args):
        return subprocess.check_output(["git", "-C", str(self.upstream), *args], text=True).strip()

    def tag(self):
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=Theme Test", "-c", "user.email=theme-test@example.invalid",
                 "commit", "-qm", "Portable theme fixture")
        self.git("tag", "v9.0.0")
        return self.git("rev-parse", "HEAD")

    def run_sync(self, modified="2026-12-02"):
        with contextlib.redirect_stdout(io.StringIO()):
            return sync(self.upstream, "v9.0.0", self.stores, self.approved, modified)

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
        for _, sources, directory in self.stores:
            self.assertEqual(list(sources.iterdir()), [])
            self.assertEqual(json.loads((directory / "index.json").read_bytes())["themes"], [])
        (self.approved / "NOTICE").write_text("Changed", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "NOTICE differs"):
            self.run_sync()

    def test_new_vector_sidecar_exports_without_an_app_specific_renderer(self):
        theme = self.swift("云端赛道", "CloudRaceTheme", "cloud-race")
        self.vector_layout(theme.with_suffix(".ios.dashx-v2.json"))
        self.tag()
        report = self.run_sync()
        self.assertEqual([(entry["platform"], entry["schema"]) for entry in report["added"]], [("ios", 2)])
        self.assertEqual(self.stored_bundle("ios", 2, "cloud-race")["schema"], 2)
        self.assertFalse(self.catalog("android", 2).exists())

    def test_platform_v3_sidecars_override_shared_layout_and_keep_legacy_fallbacks(self):
        theme = self.swift("双端", "DualTheme", "dual")
        self.vector_layout(theme.with_suffix(".dashx-v2.json"))
        self.vector_layout(theme.with_suffix(".dashx-v3.json"), schema=3, frame=[12, 66, 100, 100])
        ios_frame = [36, 72, 100, 100]
        android_frame = [48, 80, 110, 120]
        self.vector_layout(theme.with_suffix(".ios.dashx-v3.json"), schema=3, frame=ios_frame)
        self.vector_layout(theme.with_suffix(".android.dashx-v3.json"), schema=3, frame=android_frame)
        other = self.swift("旧版回退", "LegacyTheme", "legacy")
        self.layout(other.with_suffix(".dashx.json"), "#080D12")
        self.vector_layout(other.with_suffix(".dashx-v3.json"), schema=3)
        self.tag()

        report = self.run_sync()
        added = {(row["platform"], row["id"], row["schema"]) for row in report["added"]}
        self.assertEqual(added, {
            ("ios", "dual", 3), ("ios", "dual", 2), ("android", "dual", 3), ("android", "dual", 2),
            ("ios", "legacy", 3), ("ios", "legacy", 1), ("android", "legacy", 3), ("android", "legacy", 1),
        })
        self.assertEqual(report["needs_adaptation"], [])
        self.assertEqual(self.stored_bundle("ios", 3, "dual")["navigationFrame"], ios_frame)
        self.assertEqual(self.stored_bundle("android", 3, "dual")["navigationFrame"], android_frame)
        for platform in ("ios", "android"):
            self.assertEqual(self.stored_bundle(platform, 3, "legacy")["schema"], 3)
            self.assertEqual(self.stored_bundle(platform, 1, "legacy")["schema"], 1)
            self.assertEqual(self.stored_bundle(platform, 2, "dual")["schema"], 2)

        repeated = self.run_sync(modified="2026-12-03")
        self.assertEqual(repeated["added"], [])
        self.assertEqual(repeated["updated"], [])
        self.assertEqual(len(repeated["existing"]), len(added))

    def test_platform_v3_only_stays_in_its_store(self):
        for platform in ("ios", "android"):
            theme = self.swift(f"仅 {platform}", f"{platform.title()}Theme", f"{platform}-only")
            filename = theme.with_suffix(f".{platform}.dashx-v3.json")
            # v3 also accepts the existing vector widgets.
            scene = self.vector_layout(filename)
            scene["schema"] = 3
            filename.write_text(json.dumps(scene), encoding="utf-8")
        self.tag()

        report = self.run_sync()
        self.assertEqual({(row["platform"], row["id"], row["schema"]) for row in report["added"]},
                         {("ios", "ios-only", 3), ("android", "android-only", 3)})
        self.assertEqual({(row["platform"], row["id"]) for row in report["needs_adaptation"]},
                         {("ios", "android-only"), ("android", "ios-only")})
        for platform in ("ios", "android"):
            catalog = json.loads((self.catalog(platform, 3) / "index.json").read_bytes())
            self.assertEqual([row["id"] for row in catalog["themes"]], [f"{platform}-only"])
            self.assertEqual(self.stored_bundle(platform, 3, f"{platform}-only")["schema"], 3)

    def test_invalid_v3_reports_schema_and_allows_v2_sync(self):
        theme = self.swift("部分兼容", "InvalidV3Theme", "partial")
        self.vector_layout(theme.with_suffix(".dashx-v2.json"))
        self.vector_layout(theme.with_suffix(".ios.dashx-v3.json"), schema=3, without=("powerUnit",))
        self.tag()

        report = self.run_sync()
        self.assertEqual([(row["platform"], row["schema"]) for row in report["added"]],
                         [("ios", 2), ("android", 2)])
        issue, = report["needs_adaptation"]
        self.assertEqual((issue["platform"], issue["schema"]), ("ios", 3))
        self.assertIn("needs live power", issue["reason"])
        self.assertFalse(self.catalog("ios", 3).exists())

    def test_generates_local_v3_on_a_sync_without_new_source_bundles(self):
        theme = self.swift("已在本地", "LocalTheme", "local-theme")
        self.tag()
        _, ios_sources, _ = self.stores[0]
        target = ios_sources / "vector-v3" / "local-theme.json"
        target.parent.mkdir()
        scene = self.vector_layout(target, schema=3)
        scene.update({
            "id": "local-theme", "title": "本地版本", "subtitle": "",
            "attribution": {
                "author": "Local author", "authorUrl": "https://github.com/example",
                "sourceUrl": "https://github.com/example/local", "modified": "2026-12-01",
            },
        })
        target.write_text(json.dumps(scene), encoding="utf-8")
        original = target.read_bytes()
        self.assertFalse(self.catalog("ios", 3).exists())

        report = self.run_sync()
        self.assertEqual(report["added"], [])
        self.assertEqual(report["updated"], [])
        entry, = report["existing"]
        self.assertEqual((entry["id"], entry["platform"], entry["schema"]), ("local-theme", "ios", 3))
        issue, = report["needs_adaptation"]
        self.assertEqual((issue["platform"], issue["source"]), ("android", theme.relative_to(self.upstream).as_posix()))
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual(self.stored_bundle("ios", 3, "local-theme")["title"], "本地版本")
