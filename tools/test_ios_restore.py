"""Exercise the restore audit without a mounted NAS or an Apple SDK."""
import contextlib
import io
from pathlib import Path
import runpy
import tempfile
import unittest

audit = runpy.run_path(str(Path(__file__).with_name("check-ios-restore.py")))


class RestoreChecks(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.folder = self.root / "build"
        self.folder.mkdir()
        self.product = self.folder / "WWP"
        self.product.write_bytes(b"product")
        self.record = {"directory": "build", "files": {
            "build": None, "build/WWP": audit["checksum"](self.product)}}

    def compare(self):
        with contextlib.redirect_stdout(io.StringIO()) as log:
            audit["compare"](self.root, self.record)
        return log.getvalue()

    def test_appledouble(self):
        sidecar = self.folder / "._WWP"
        sidecar.write_bytes(bytes.fromhex("0005160700020000") + b"Mac OS X")
        self.assertIn("AppleDouble 1", self.compare())
        self.product.unlink()
        with self.assertRaises(ValueError):
            self.compare()

    def test_unexpected_sidecar(self):
        (self.folder / "._WWP").write_bytes(b"unrecognized")
        with self.assertRaises(ValueError):
            self.compare()

    def test_unpaired_sidecar(self):
        (self.folder / "._other").write_bytes(bytes.fromhex("0005160700020000"))
        with self.assertRaises(ValueError):
            self.compare()

    def test_changed_product(self):
        self.product.write_bytes(b"other")
        with self.assertRaises(ValueError):
            self.compare()

    def test_duplicate_index(self):
        index = self.root / "SHA256SUMS"
        index.write_text("1234  build.tar.gz\n" * 2)
        with self.assertRaisesRegex(ValueError, "Invalid index"):
            audit["check"](index, self.root, 449, self.root)


if __name__ == "__main__":
    unittest.main()
