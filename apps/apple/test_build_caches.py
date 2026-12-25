import importlib.util
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("clean", Path(__file__).with_name("clean-build-caches.py"))
clean = importlib.util.module_from_spec(spec)
spec.loader.exec_module(clean)


class CacheTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name).resolve()
        self.enterContext(patch.object(clean, "ROOT", root))
        self.folder = root / "upgrade350/build"
        self.product = self.folder / "Build/Products"
        self.product.mkdir(parents=True)
        self.cache = self.folder / "ModuleCache.noindex"
        self.cache.mkdir()
        self.info = self.folder / "info.plist"
        self.info.write_bytes(plistlib.dumps(dict(WorkspacePath=str(
            root / clean.FROZEN_TESTS["upgrade350/build"] / "WWP.xcodeproj"))))

    def test_scope(self):
        self.assertEqual([p for p, *_ in clean.candidates()], [self.cache])
        self.info.write_bytes(plistlib.dumps(dict(WorkspacePath="other")))
        self.assertEqual(list(clean.candidates()), [])

    def test_test_index_is_opt_in_and_isolated(self):
        build = clean.ROOT / "build"
        index = build / "Index.noindex"
        index.mkdir(parents=True)
        (build / "ModuleCache.noindex").mkdir()
        info = build / "info.plist"
        info.write_bytes(plistlib.dumps(dict(WorkspacePath=str(clean.APPLE / "WWP.xcodeproj"))))
        self.assertEqual([p for p, *_ in clean.candidates()], [self.cache])
        self.assertEqual([p for p, *_ in clean.candidates(test_index_only=True)], [index])
        info.write_bytes(plistlib.dumps(dict(WorkspacePath="other")))
        self.assertEqual(list(clean.candidates(test_index_only=True)), [])

    def test_replaced(self):
        entry, = clean.candidates()
        self.cache.rename(self.folder / "old")
        self.cache.mkdir()
        self.assertFalse(clean.unchanged(entry))

    def test_link(self):
        self.cache.rmdir()
        self.cache.symlink_to(self.product)
        self.assertEqual(list(clean.candidates()), [])

    def test_busy_then_idle(self):
        with patch.object(sys, "argv", ["clean", "--apply"]), patch.object(clean.platform, "system", return_value="Darwin"), \
             patch.object(clean.subprocess, "check_output", side_effect=[
                 "", b"p123\0\nf2\0n" + bytes(self.product / "app") + b"\0", "", b"p123\0"]):
            clean.main()
            self.assertTrue(self.cache.exists())
            clean.main()
            self.assertFalse(self.cache.exists())
            self.assertTrue(self.product.exists())


if __name__ == "__main__":
    unittest.main()
