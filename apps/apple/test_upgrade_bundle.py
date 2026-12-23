"""Portable checks for comparing simulator products before and after installation."""
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch


runner = runpy.run_path(str(Path(__file__).with_name("test-upgrade-resume.py")))


class BundleTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.app = Path(tmp.name) / "WWP.app"
        self.app.mkdir()
        (self.app / "Assets.car").write_bytes(b"icons")
        (self.app / "WWP").write_bytes(b"binary")
        self.expected = runner["bundle_manifest"](self.app)

    def test_simulator_build_skips_index(self):
        root = self.app.parent.resolve()
        output = root / "products"
        with patch("subprocess.run") as run:
            product = runner["build_current"](root, "simulator", output)
        self.assertEqual(product, output / "WWP.app")
        command = run.call_args.args[0]
        self.assertIn("COMPILER_INDEX_STORE_ENABLE=NO", command)
        self.assertIn("CONFIGURATION_BUILD_DIR=" + str(output), command)

    def test_identical(self):
        self.assertEqual(set(self.expected), {"Assets.car", "WWP"})
        runner["check_bundle"](self.app, self.expected)

    def test_resource_replaced_with_same_size(self):
        (self.app / "Assets.car").write_bytes(b"other")
        with self.assertRaisesRegex(RuntimeError, "Assets.car"):
            runner["check_bundle"](self.app, self.expected)

    def test_added_and_missing(self):
        (self.app / "WWP").rename(self.app / "renamed")
        with self.assertRaisesRegex(RuntimeError, "2 file"):
            runner["check_bundle"](self.app, self.expected)


if __name__ == "__main__":
    unittest.main()
