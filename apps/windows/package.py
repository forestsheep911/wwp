"""Package an isolated dotnet publish directory with NSIS and verify with 7-Zip."""
from pathlib import Path
import filecmp, os, shutil, subprocess, sys, tempfile, zipfile
import xml.etree.ElementTree as ET

here = Path(__file__).resolve().parent
root = Path(sys.argv[1]).resolve(strict=True)
version = ET.parse(here / "WWP.csproj").findtext(".//Version").removesuffix(".0")
output = root.parent / f"WWP-Windows-x64-{version}-Setup.exe"
# macOS creates AppleDouble metadata on NAS exports. Keep the installer,
# removal script and extracted manifest on the same payload list.
entries = sorted(p for p in root.rglob("*")
                 if not any(part.startswith("._") or part == ".DS_Store"
                            for part in p.relative_to(root).parts))
files = [p for p in entries if p.is_file()]
if any(p.is_symlink() for p in entries):
    raise ValueError("Unexpected link in publish directory")
if root / "WWP.exe" not in files or any(p.suffix == ".pdb" or "$" in str(p.relative_to(root)) for p in files):
    raise ValueError("Unexpected publish directory")
# Validate the published app, including stale outputs from earlier local-library builds.
assembly = (root / "WWP.dll").read_bytes()
if ("CatalogWindow.xaml".encode("utf-16-le") not in assembly
        or "Cinema.xaml".encode("utf-16-le") in assembly
        or "library.json".encode("utf-16-le") in assembly
        or (root / "Media").exists()):
    raise ValueError("Expected an online-only WWP build with direct catalog startup")
with tempfile.TemporaryDirectory(dir=root.parent) as temp:
    folder = Path(temp)
    removal = folder / "remove.nsh"
    with removal.open("w", encoding="utf-8-sig") as script:
        for path in reversed(entries):
            name = str(path.relative_to(root)).replace("/", "\\")
            op = "Delete" if path.is_file() else "RMDir"
            print(f'{op} "$INSTDIR\\{name}"', file=script)
    flag = "/D" if os.name == "nt" else "-D"
    subprocess.run(["makensis", flag + "PAYLOAD=" + str(root), flag + "OUTPUT=" + str(output),
                    flag + "VERSION=" + version, flag + "REMOVE_LIST=" + str(removal),
                    here / "installer.nsi"], check=True)
    seven = shutil.which("7zz") or "7z"
    listing = subprocess.check_output([seven, "l", "-ba", "-slt", "-sccUTF-8", output], encoding="utf-8")
    members = sorted(line[7:].replace("\\", "/") for line in listing.splitlines()
                     if line.startswith("Path = "))
    expected = [p.relative_to(root).as_posix() for p in files] + ["$PLUGINSDIR/System.dll", "Uninstall.exe"]
    if members != sorted(expected):
        raise ValueError(f"Installer manifest mismatch: {set(members) ^ set(expected)}")
    subprocess.run([seven, "x", output, "-o" + temp], check=True)
    for path in files:
        if not filecmp.cmp(path, folder / path.relative_to(root), shallow=False):
            raise ValueError(path)
    print("Verified", len(files), "published files")
with zipfile.ZipFile(output.with_suffix(".zip"), "w") as package:
    package.write(output, output.name)
