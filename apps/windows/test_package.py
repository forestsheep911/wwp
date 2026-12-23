"""Exercise the real NSIS installer with a small, synthetic publish tree."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
import zipfile


@unittest.skipUnless(shutil.which("makensis") and (shutil.which("7zz") or shutil.which("7z")),
                     "requires NSIS and 7-Zip")
class InstallerChecks(unittest.TestCase):
    def test_metadata_and_stale_local_build(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory) / "publish tree"
            locale = root / "zh-Hans"
            locale.mkdir(parents=True)
            (root / "WWP.exe").write_bytes(b"fixture")
            assembly = root / "WWP.dll"
            assembly.write_bytes("CatalogWindow.xaml".encode("utf-16-le"))
            (locale / "Resources.dll").write_bytes(b"resources")
            for path in (root / ".DS_Store", root / "._WWP.exe", locale / "._Resources.dll"):
                path.write_bytes(b"metadata")
            command = [sys.executable, str(Path(__file__).with_name("package.py")), str(root)]
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("Verified 3 published files", result.stdout)
            with zipfile.ZipFile(next(root.parent.glob("*Setup.zip"))) as archive:
                exe = next(root.parent.glob("*Setup.exe"))
                self.assertEqual(archive.namelist(), [exe.name])
                self.assertEqual(archive.read(exe.name), exe.read_bytes())
            assembly.write_bytes(assembly.read_bytes() + "Cinema.xaml".encode("utf-16-le"))
            stale = subprocess.run(command, capture_output=True, text=True)
            self.assertNotEqual(stale.returncode, 0)
            self.assertIn("Expected an online-only WWP build", stale.stderr)


if __name__ == "__main__":
    unittest.main()
