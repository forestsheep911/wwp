"""List or clear reproducible caches from retired WWP Xcode build directories."""
import argparse
import json
import os
from pathlib import Path
import platform
import plistlib
import re
import shutil
import subprocess

APPLE = Path(__file__).resolve().parent
ROOT = APPLE.parents[1] / ".local-data" / "apple"
RETIRED = re.compile(r"mac(?:8[3-9]|9[0-9]|10[01])(?:reveal)?-build|lock92-build3?|overlay(?:421|426|456|461)|phone(?:69(?:-18)?|70(?:-three)?)|upgrade438-build|volumeAir247")
CACHES = ("CompilationCache.noindex", "ModuleCache.noindex", "SDKExplicitPrecompiledModules",
          "SDKStatCaches.noindex", "Index.noindex", "Build/Intermediates.noindex")


# These DerivedData roots belong to frozen upgrade tests, not the live project.
FROZEN_TESTS = {
    "upgrade184/build": "upgrade184",
    "upgrade187to200/build": "upgrade187to200",
    "upgrade307/first-unsigned/WWP-iOS-0.101.6-307/build": "WWP-iOS-0.101.6-307/apps/apple",
    "upgrade350/build": "WWP-iOS-0.101.49-350/apps/apple",
    "upgrade376/build": "WWP-iOS-0.101.75-376/apps/apple",
    "upgrade438-build": "WWP-iOS-0.102.45-446/apps/apple",
    "overlay421": "WWP-iOS-0.102.20-421/apps/apple",
    "overlay426": "WWP-iOS-0.102.25-426/apps/apple",
    "overlay456": "WWP-iOS-0.102.55-456/apps/apple",
    "diagnostic389/WWP-iOS-0.101.88-389/build": "WWP-iOS-0.101.88-389/apps/apple",
}


def projects():
    for relative, source in FROZEN_TESTS.items():
        folder = ROOT / relative
        if folder.resolve() == folder and (folder / "Build/Products").is_dir():
            yield folder, ROOT / source / "WWP.xcodeproj"
    for folder in sorted(ROOT.iterdir()):
        if folder.is_symlink() or not folder.is_dir():
            continue
        project = APPLE / "WWP.xcodeproj"
        if re.fullmatch(r"WWP-iOS-[0-9.]+-(168|421|426|49[1-9]|50[0-9]|510)", folder.name):
            project = folder / "apps/apple/WWP.xcodeproj"
            folder = folder / "build"
            products = folder / "Build/Products/Release-iphoneos"
            if not (products / "WWP.app.dSYM").is_dir() or not (products / "WWP.app").is_dir():
                continue
        elif not RETIRED.fullmatch(folder.name):
            continue
        yield folder, project


def candidates(test_index_only=False):
    targets = [(ROOT / "build", APPLE / "WWP.xcodeproj")] if test_index_only else projects()
    for folder, project in targets:
        if folder.resolve() != folder:
            continue
        info = folder / "info.plist"
        if not info.is_file() or info.is_symlink():
            continue
        if plistlib.loads(info.read_bytes()).get("WorkspacePath") != str(project):
            continue
        for name in (("Index.noindex",) if test_index_only else CACHES):
            path = folder / name
            if path.is_dir() and path.resolve() == path and not path.is_mount():
                yield path, folder, identity(path), identity(info)


def identity(path):
    stat = path.lstat()
    return stat.st_dev, stat.st_ino, stat.st_mtime_ns, stat.st_ctime_ns


def active_paths():
    # Include executable mappings and working directories, even for non-Xcode tools.
    output = subprocess.check_output(["lsof", "-nP", "-u", str(os.getuid()), "-Fn0"])
    prefix = b"n" + os.fsencode(ROOT) + b"/"
    return {Path(os.fsdecode(field[1:])) for field in output.split(b"\0") if field.startswith(prefix)}


def unchanged(entry):
    path, folder, prior, info = entry
    try:
        return (path.resolve() == path and not path.is_mount() and identity(path) == prior
                and identity(folder / "info.plist") == info)
    except OSError:
        return False


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--test-index-only", action="store_true",
                        help="Only the unused index of the command-line iOS test build")
    args = parser.parse_args()
    if platform.system() != "Darwin" or ROOT.resolve() != ROOT:
        parser.error("Expected a local macOS WWP build root")
    paths = list(candidates(args.test_index_only))
    if args.apply:
        processes = subprocess.check_output(["ps", "-axo", "comm="], text=True)
        if any(Path(line.strip()).name in {"xcodebuild", "swift-frontend", "swiftc", "XCBBuildService"}
               for line in processes.splitlines()):
            parser.error("Xcode or Swift build processes still active")
    before = shutil.disk_usage(ROOT).free
    busy = active_paths() if args.apply and paths else set()
    count = 0
    for entry in paths:
        path, folder, *_ = entry
        if any(p == folder or folder in p.parents for p in busy) or not unchanged(entry):
            print(json.dumps({"skipped": str(path.relative_to(ROOT))}), flush=True)
            continue
        count += 1
        print(json.dumps({"cache": str(path.relative_to(ROOT))}), flush=True)
        if args.apply:
            shutil.rmtree(path)
    print(json.dumps({"applied": args.apply, "count": count, "freeBefore": before,
                      "freeAfter": shutil.disk_usage(ROOT).free}))


if __name__ == "__main__":
    main()
