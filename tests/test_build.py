"""Release packaging regression tests; temporary data stays on the project drive."""
import contextlib
import importlib.util
import io
from pathlib import Path
import shutil
import tempfile
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("swmg_build", ROOT / "build.py")
builder = importlib.util.module_from_spec(spec)
spec.loader.exec_module(builder)


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        scratch = ROOT / "work"
        scratch.mkdir(exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(prefix="package-test-", dir=scratch)
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        shutil.copytree(ROOT / "SWMG", self.root / "SWMG")
        for name in ("README.md", "CHANGELOG.md", "LICENSE.txt"):
            if (ROOT / name).exists():
                shutil.copyfile(ROOT / name, self.root / name)
        self.toc = self.root / "SWMG/SWMG.toc"

    def edit_toc(self, old, new):
        text = self.toc.read_text(encoding="utf-8")
        self.assertIn(old, text)
        self.toc.write_text(text.replace(old, new), encoding="utf-8")

    def test_manifest_and_single_install_root(self):
        version, files = builder.release_files(self.root)
        self.assertTrue(version)
        self.assertIn("SWMG/SWMG.toc", files)
        self.assertIn("SWMG/DisenchantUI.lua", files)
        self.assertTrue(all(name.startswith("SWMG/") for name in files))
        self.assertNotIn("SWMG/Data.lua", files)
        self.assertNotIn("SWMG/UI.lua", files)

    def test_upgrade_reader_is_in_the_right_order(self):
        self.edit_toc("Persistence.lua\nPriceStorage.lua", "PriceStorage.lua\nPersistence.lua")
        with self.assertRaisesRegex(ValueError, "Persistence.lua before PriceStorage.lua"):
            builder.release_files(self.root)

    def test_old_changelog_entry_cannot_mask_a_version_mismatch(self):
        path = self.root / "CHANGELOG.md"
        path.write_text("# Changelog\n\n## 4.0.0\n" + path.read_text(encoding="utf-8"), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "CHANGELOG"):
            builder.release_files(self.root)

    def test_private_repair_cannot_ship_in_an_otherwise_valid_module(self):
        with (self.root / "SWMG/Persistence.lua").open("a", encoding="utf-8") as stream:
            stream.write("\n-- Installation-specific, one-time repair\n")
        with self.assertRaisesRegex(ValueError, "Private repair"):
            builder.release_files(self.root)

    def test_farm_chest_texture_is_packaged(self):
        path = "SWMG/Art/FarmChest.tga"
        _, files = builder.release_files(self.root)
        self.assertEqual(files[path], (self.root / path).read_bytes())
        (self.root / path).write_bytes(b"broken texture")
        with self.assertRaisesRegex(ValueError, "Invalid chest texture"):
            builder.release_files(self.root)

    def test_ui_font_and_license_are_packaged(self):
        _, files = builder.release_files(self.root)
        font = "SWMG/Fonts/BarlowSemiCondensed-SemiBold.ttf"
        self.assertEqual(files[font], (self.root / font).read_bytes())
        self.assertIn(b"SIL OPEN FONT LICENSE", files["SWMG/Fonts/OFL.txt"])
        (self.root / font).unlink()
        with self.assertRaisesRegex(ValueError, "Missing"):
            builder.release_files(self.root)

    def test_project_license_is_required(self):
        (self.root / "LICENSE.txt").unlink()
        with self.assertRaisesRegex(ValueError, "Missing"):
            builder.release_files(self.root)

    def test_private_and_unlisted_files_are_excluded(self):
        for name in ("private-save.txt", ".env", "debug.log", "old.zip"):
            (self.root / "SWMG" / name).write_text("do not publish", encoding="utf-8")
        _, files = builder.release_files(self.root)
        self.assertFalse(any(b"do not publish" in data for data in files.values()))

    def test_missing_module_is_rejected(self):
        (self.root / "SWMG/Main.lua").unlink()
        with self.assertRaisesRegex(ValueError, "TOC/source mismatch"):
            builder.release_files(self.root)

    def test_orphan_lua_is_rejected(self):
        (self.root / "SWMG/forgotten.lua").write_text("-- orphan", encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "unlisted"):
            builder.release_files(self.root)

    def test_duplicate_module_is_rejected(self):
        self.edit_toc("Main.lua", "Engine.lua\nMain.lua")
        with self.assertRaisesRegex(ValueError, "Duplicate TOC module"):
            builder.release_files(self.root)

    def test_path_escape_is_rejected(self):
        self.edit_toc("Engine.lua", "../outside.lua")
        with self.assertRaisesRegex(ValueError, "Unsafe"):
            builder.release_files(self.root)

    def test_lua_bom_is_rejected(self):
        path = self.root / "SWMG/Engine.lua"
        path.write_bytes(b"\xef\xbb\xbf" + path.read_bytes())
        with self.assertRaisesRegex(ValueError, "BOM"):
            builder.release_files(self.root)

    def test_version_and_changelog_must_match(self):
        self.edit_toc("## Version: " + builder.release_files(self.root)[0], "## Version: 1.2.3-beta2")
        with self.assertRaisesRegex(ValueError, "CHANGELOG"):
            builder.release_files(self.root)
        (self.root / "CHANGELOG.md").write_text("# 1.2.3-beta2\n", encoding="utf-8")
        with contextlib.redirect_stdout(io.StringIO()):
            result = builder.build(self.root)
        self.assertEqual(result.name, "SWMG-1.2.3-beta2.zip")

    def test_archive_is_reproducible_and_exact(self):
        _, files = builder.release_files(self.root)
        with contextlib.redirect_stdout(io.StringIO()):
            output = builder.build(self.root)
            first = output.read_bytes()
            builder.build(self.root)
        self.assertEqual(first, output.read_bytes())
        with zipfile.ZipFile(output) as archive:
            self.assertIsNone(archive.testzip())
            self.assertEqual(set(archive.namelist()), set(files))
            for name, content in files.items():
                self.assertEqual(archive.read(name), content)

    def test_compatibility_name_and_notices_are_required(self):
        self.edit_toc("## SavedVariables: ForeverDisenchantDB", "## SavedVariables: SWMGDB")
        with self.assertRaisesRegex(ValueError, "SavedVariables"):
            builder.release_files(self.root)
        self.edit_toc("## SavedVariables: SWMGDB", "## SavedVariables: ForeverDisenchantDB")
        (self.root / "SWMG/THIRD-PARTY-NOTICES.txt").unlink()
        with self.assertRaisesRegex(ValueError, "Missing"):
            builder.release_files(self.root)


if __name__ == "__main__":
    unittest.main(verbosity=2)
