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
