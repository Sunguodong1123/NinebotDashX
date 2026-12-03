import contextlib
from hashlib import sha256
import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from tools import theme_store as store


def bundle(identifier="night"):
    return {
        "schema": 1,
        "id": identifier,
        "title": "暗夜",
        "subtitle": "",
        "background": "#050810",
        "layers": [
            {"kind": "ellipse", "rect": [1, 49, 846, 430], "color": "#307C92"},
            {"kind": "pulse", "rect": [30, 64, 760, 390], "color": "#15496B", "period": 1.6},
            {"kind": "arc", "key": "speed", "rect": [60, 60, 100, 100], "color": "#41C7D9"},
            {"kind": "value", "key": "speed", "rect": [240, 96, 300, 180], "color": "#FFFFFF", "size": 96},
            {"kind": "text", "rect": [250, 276, 280, 40], "color": "#B4BECF", "text": "km/h"},
        ],
        "attribution": {
            "author": "示例作者",
            "authorUrl": "https://github.com/example",
            "sourceUrl": "https://github.com/example/themes/blob/main/night.json",
            "modified": "2026-12-02",
        },
    }


def vector_bundle(identifier="orbit"):
    art = bundle(identifier)
    return {
        "schema": 2,
        "id": identifier,
        "title": "星空",
        "subtitle": "",
        "attribution": art["attribution"],
        "paths": [[["M", 0, 0], ["Q", 2, 3, 8, 12], ["Z"]]],
        "background": [["rect", [0, 0, 848, 480], [0, 5, 20, 1]]],
        "layers": [
            ["speed", [248, 80, 352, 180], [255, 255, 255, 1], [0] * 10, 91, 113, 1.06, 7, 7],
            ["path", 0, [80, 80, 80, 1], ["drive", 0.5, [255, 80, 60, 1]]],
        ],
        "navigation": True,
    }


def vector_v3_bundle(identifier="night-drive"):
    theme = vector_bundle(identifier)
    blue, green, red = [0, 75, 160, 1], [0, 110, 45, 1], [180, 0, 10, 1]
    palette = [blue, green, red]
    stops = [[0, palette], [1, palette]]
    theme["schema"] = 3
    theme["navigationFrame"] = [12, 94, 205, 200]
    theme["background"].extend([
        ["paintLinear", 0, 0, 48, 0, 460, stops],
        ["paintRadial", 0, 424, 270, 300, 100, stops],
        ["paintStroke", 0, 2.4, palette],
    ])
    theme["layers"].extend([
        ["value", "powerNumber", 155, 212, 72, [255, 255, 255, 1], "center", 0, 145, 0.6, 0, 132],
        ["nosBar", [123, 73, 119, 8], 84, 77, 15, blue, red],
        ["batteryBar", [348, 452, 151, 8], [255, 255, 255, 1], [255, 255, 255, 0.25]],
    ])
    return theme


class ThemeStoreTests(unittest.TestCase):
    def setUp(self):
        self.tmp = TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.stores = []
        for platform in ("ios", "android"):
            source = self.root / "source" / platform
            source.mkdir(parents=True)
            self.stores.append((platform, source, self.root / "published" / platform))

    def write_source(self, index, data):
        source = self.stores[index][1] / (data["id"] + ".json")
        source.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
        return source

    def run_store(self, check=False):
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            return store.generate(self.stores, check=check)

    def catalog(self, index):
        directory = self.stores[index][2]
        return json.loads((directory / "index.json").read_bytes())

    def test_vector_catalog_is_separate_and_preserves_legacy_catalog(self):
        stores = [(p, src, out / "v1") for p, src, out in self.stores]
        self.write_source(0, bundle())
        with contextlib.redirect_stdout(io.StringIO()):
            store.generate(stores)
        _, ios_sources, legacy = stores[0]
        old_index = (legacy / "index.json").read_bytes()
        vectors = ios_sources / "vector"
        vectors.mkdir()
        (vectors / "orbit.json").write_bytes(store.encode(vector_bundle(), "fixture"))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(store.generate(stores), 0)
            self.assertEqual(store.generate(stores, check=True), 0)
        self.assertEqual((legacy / "index.json").read_bytes(), old_index)
        self.assertFalse(stores[1][2].with_name("v2").exists())
        new_store = legacy.with_name("v2")
        index = json.loads((new_store / "index.json").read_bytes())
        self.assertEqual(index["schema"], 2)
        self.assertEqual([entry.get("schema", 1) for entry in index["themes"]], [1, 2])
        for entry in index["themes"]:
            data = (new_store / "objects" / (entry["sha256"] + ".json")).read_bytes()
            self.assertEqual(sha256(data).hexdigest(), entry["sha256"])

    def test_vector_scene_requires_bounded_path_references_and_live_speed(self):
        valid = vector_bundle()
        self.assertEqual(store.validate_bundle(valid, "fixture"), valid)
        invalid = [
            {**valid, "paths": [[["L", 3, 4]]]},
            {**valid, "paths": [[["M", float("nan"), 3]]]},
            {**valid, "paths": [[["M", 0, 0]] + [["L", 3, 4]] * 30_000]},
            {**valid, "layers": [["path", 32, [1, 2, 3, 1]]]},
            {**valid, "layers": [["text", "42", 8, 9, 22, [2, 3, 4, 1], "left", 0]]},
            {**valid, "background": [["power", 3, 4, 40, [1, 2, 3, 1], 0]]},
        ]
        for pack in invalid:
            with self.assertRaises(ValueError):
                store.validate_bundle(pack, "fixture")
        repeated = {**valid, "paths": [[["M", 0, 0]] + [["L", 3, 4]] * 15_000]}
        with self.assertRaisesRegex(ValueError, "per frame"):
            store.validate_bundle(repeated, "fixture")

    def test_version_three_keeps_platform_catalogs_separate_and_preserves_legacy_editions(self):
        stores = [(p, src, out / "v1") for p, src, out in self.stores]
        for number, (_, sources, _) in enumerate(stores):
            self.write_source(number, bundle())
            vectors = sources / "vector"
            vectors.mkdir()
            (vectors / "orbit.json").write_bytes(store.encode(vector_bundle(), "fixture"))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(store.generate(stores), 0)
            old_files = {
                path: path.read_bytes()
                for _, _, v1 in stores
                for catalog in (v1, v1.with_name("v2"))
                for path in catalog.rglob("*.json")
            }
            for platform, sources, _ in stores:
                v3_sources = sources / "vector-v3"
                v3_sources.mkdir()
                data = {**vector_v3_bundle(), "title": f"{platform} v3 测试主题"}
                (v3_sources / "night-drive.json").write_bytes(store.encode(data, "fixture"))
                self.assertEqual(store.generate(stores), 0)
                if platform == "ios":
                    self.assertFalse(stores[1][2].with_name("v3").exists())
            self.assertEqual(store.generate(stores, check=True), 0)
        self.assertEqual({
            path: path.read_bytes()
            for _, _, v1 in stores
            for catalog in (v1, v1.with_name("v2"))
            for path in catalog.rglob("*.json")
        }, old_files)
        for platform, _, v1 in stores:
            v3 = v1.with_name("v3")
            index = json.loads((v3 / "index.json").read_bytes())
            self.assertEqual(index["schema"], 3)
            self.assertEqual([entry.get("schema", 1) for entry in index["themes"]], [1, 2, 3])
            self.assertEqual(index["themes"][-1]["title"], f"{platform} v3 测试主题")
            for entry in index["themes"]:
                self.assertEqual(entry["platforms"], [platform])
                data = (v3 / "objects" / (entry["sha256"] + ".json")).read_bytes()
                self.assertEqual(sha256(data).hexdigest(), entry["sha256"])

    def test_version_three_prefers_same_id_upgrades_and_retains_legacy_objects(self):
        stores = [(p, src, out / "v1") for p, src, out in self.stores]
        self.write_source(0, bundle())
        _, sources, v1 = stores[0]
        v2 = v1.with_name("v2")
        v3 = v1.with_name("v3")
        vectors = sources / "vector"
        vectors.mkdir()
        (vectors / "orbit.json").write_bytes(store.encode(vector_bundle(), "fixture"))
        v3_sources = sources / "vector-v3"
        v3_sources.mkdir()
        (v3_sources / "night-drive.json").write_bytes(store.encode(vector_v3_bundle(), "fixture"))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(store.generate(stores), 0)
        old_files = {path: path.read_bytes() for directory in (v1, v2) for path in directory.rglob("*.json")}
        cached_themes = json.loads((v3 / "index.json").read_bytes())["themes"]

        for identifier in ("night", "orbit"):
            source = v3_sources / f"{identifier}.json"
            source.write_bytes(store.encode(vector_v3_bundle(identifier), "fixture"))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(store.generate(stores), 0)
            self.assertEqual(store.generate(stores, check=True), 0)

        self.assertEqual(
            {path: path.read_bytes() for directory in (v1, v2) for path in directory.rglob("*.json")},
            old_files,
        )
        themes = json.loads((v3 / "index.json").read_bytes())["themes"]
        self.assertEqual([(entry["id"], entry["schema"]) for entry in themes],
                         [("night", 3), ("orbit", 3), ("night-drive", 3)])
        for entry in cached_themes + themes:
            digest = entry["sha256"]
            data = (v3 / "objects" / f"{digest}.json").read_bytes()
            self.assertEqual(sha256(data).hexdigest(), digest)

        (vectors / "night.json").write_bytes(store.encode(vector_bundle("night"), "fixture"))
        with self.assertRaisesRegex(ValueError, "duplicate IDs"):
            store.generate(stores)

    def test_version_three_validates_navigation_paint_and_layer_placements(self):
        valid = vector_v3_bundle()
        self.assertEqual(store.validate_bundle(valid, "fixture"), valid)
        for field, value in [
            ("paths", [[["M", 0, 0], ["Z"], ["L", 1, 1]]]),
            ("navigationFrame", [12, 47, 205, 200]),
            ("navigationFrame", [743, 94, 205, 200]),
            ("navigation", False),
            ("schema", 2),
            ("background", [["paintLinear", 0, 0, 48, 0, 48, valid["background"][1][-1]]]),
            ("background", [["paintRadial", 0, 424, 270, 0, 100, valid["background"][2][-1]]]),
            ("background", [["paintLinear", 0, 0, 48, 0, 460, [[0, valid["background"][3][-1]], [0, valid["background"][3][-1]]]]]),
            ("background", [valid["layers"][-1]]),
            ("layers", valid["layers"] + [[*valid["layers"][2][:-1], 481]]),
            ("layers", valid["layers"] + [["nosArc", 10, 10, 10, 20, 20, 10, 10]]),
            ("layers", valid["layers"] + [["nosArc", 10, 10, 10, 0, 361, 10, 10]]),
        ]:
            with self.subTest(field=field, value=value):
                with self.assertRaises(ValueError):
                    store.validate_bundle({**valid, field: value}, "fixture")

    def test_canonical_objects_belong_to_separate_platform_catalogs(self):
        source_bundle = bundle()
        source_bundle["extra"] = "not for clients"
        self.write_source(0, source_bundle)
        self.write_source(1, bundle("dash"))
        self.assertEqual(self.run_store(), 0)
        for index, (platform, _, directory) in enumerate(self.stores):
            entries = self.catalog(index)["themes"]
            self.assertEqual(len(entries), 1)
            entry = entries[0]
            self.assertEqual(entry["platforms"], [platform])
            path = directory / "objects" / f'{entry["sha256"]}.json'
            data = path.read_bytes()
            self.assertEqual(sha256(data).hexdigest(), entry["sha256"])
            parsed = json.loads(data)
            self.assertEqual(parsed["id"], entry["id"])
            self.assertIn("attribution", parsed)
            self.assertNotIn("extra", parsed)
            self.assertNotIn("platforms", parsed)
        self.assertEqual(self.run_store(check=True), 0)

    def test_check_does_not_write_and_generator_retains_immutable_history(self):
        self.write_source(0, bundle())
        self.assertEqual(self.run_store(check=True), 1)
        self.assertFalse(self.stores[0][2].exists())
        self.assertEqual(self.run_store(), 0)
        old = self.catalog(0)["themes"][0]["sha256"]
        changed = bundle()
        changed["title"] = "蓝夜"
        self.write_source(0, changed)
        self.assertEqual(self.run_store(check=True), 1)
        self.assertEqual(self.catalog(0)["themes"][0]["sha256"], old)
        self.assertEqual(self.run_store(), 0)
        self.assertNotEqual(self.catalog(0)["themes"][0]["sha256"], old)
        old_path = self.stores[0][2] / "objects" / f"{old}.json"
        self.assertTrue(old_path.is_file())
        self.assertEqual(self.run_store(check=True), 0)
        old_path.write_text("{}", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "historical object SHA-256"):
            self.run_store(check=True)

    def test_invalid_layers_are_rejected_before_either_platform_is_written(self):
        self.write_source(0, bundle())
        valid = bundle("other")
        for field, value in {
            "kind": "script",
            "rect": [847, 470, 2, 12],
            "color": "#FFF",
            "size": True,
            "opacity": 1.01,
            "period": 0.74,
            "align": "diagonal",
            "key": "rpm",
        }.items():
            with self.subTest(field=field):
                invalid = bundle("other")
                invalid["layers"][3][field] = value
                self.write_source(1, invalid)
                with self.assertRaisesRegex(ValueError, field):
                    self.run_store()
                self.assertFalse(self.stores[0][2].exists())

        valid["layers"][3]["key"] = "battery"
        self.write_source(1, valid)
        with self.assertRaisesRegex(ValueError, "expected a speed"):
            self.run_store()

    def test_bad_attribution_and_malformed_numbers_are_rejected(self):
        for field, value in {
            "author": "invalid\nname",
            "authorUrl": "https://github.com.example.org/author",
            "sourceUrl": "http://github.com/example",
            "modified": "2026-02-29",
        }.items():
            with self.subTest(field=field):
                invalid = bundle()
                invalid["attribution"][field] = value
                self.write_source(0, invalid)
                with self.assertRaisesRegex(ValueError, field):
                    self.run_store()

        invalid = bundle()
        invalid["layers"][3]["opacity"] = float("nan")
        self.write_source(0, invalid)
        with self.assertRaisesRegex(ValueError, "non-finite"):
            self.run_store()


if __name__ == "__main__":
    unittest.main()
