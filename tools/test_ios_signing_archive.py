import hashlib
from pathlib import Path
import runpy
import tempfile
import unittest
import zipfile

archive = runpy.run_path(str(Path(__file__).with_name("archive-ios-signing-copies.py")))["archive"]
restore = runpy.run_path(str(Path(__file__).with_name("restore-native-packages.py")))["restore"]


class SigningArchiveTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.data = self.root / "data"
        self.index = self.root / "index"
        self.dest = self.root / "nas"
        self.names = ["WWP-iOS-0.1-5-source.zip", "WWP-iOS-0.1-5-signed-1.ipa"]
        self.signed = self.data / "apple/signed5"
        self.delivery = self.data / "delivery"
        self.signed.mkdir(parents=True)
        self.delivery.mkdir()
        for name in self.names:
            path = self.signed / name
            with zipfile.ZipFile(path, "w") as z:
                z.writestr("test.txt", b"test")
            self.save(name, path.read_bytes())

    def save(self, name, contents):
        for folder in (self.signed, self.delivery):
            (folder / name).write_bytes(contents)
            with (folder / "SHA256SUMS").open("a") as sums:
                sums.write(f"{hashlib.sha256(contents).hexdigest()}  {name}\n")

    def test_restore(self):
        stage = self.root / "stage"
        archive(self.data, [5], self.dest, self.index)
        restore(self.index, self.dest, stage, self.names)
        for name in self.names:
            self.assertEqual((stage / "apple/signed5" / name).read_bytes(), (self.signed / name).read_bytes())
            self.assertEqual((self.delivery / name).read_bytes(), (self.signed / name).read_bytes())

    def test_mismatch(self):
        (self.delivery / self.names[0]).write_bytes(b"changed")
        with self.assertRaises(ValueError):
            archive(self.data, [5], self.dest, self.index)
        self.assertFalse(self.index.exists())
        self.assertFalse(self.dest.exists())

    def test_invalid_zip(self):
        self.save(self.names[0], b"invalid")
        with self.assertRaises(zipfile.BadZipFile):
            archive(self.data, [5], self.dest, self.index)
        self.assertFalse(self.index.exists())

    def test_existing_destination(self):
        self.dest.mkdir()
        with self.assertRaises(FileExistsError):
            archive(self.data, [5], self.dest, self.index)
        self.assertFalse(self.index.exists())


if __name__ == "__main__":
    unittest.main()
