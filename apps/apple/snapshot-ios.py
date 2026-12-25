"""Freeze Apple sources and optionally build an unsigned iOS Release from the frozen copy."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import plistlib
import re
import subprocess
import tempfile
import sys
import zipfile

APPLE = Path(__file__).resolve().parent
LOCAL = APPLE.parents[1] / ".local-data"
MARKER = "WWPSource.sha256"


def inputs(root):
    for folder in ("WWP", "WWPUITests", "TVTests"):
        for path in (root / folder).rglob("*"):
            if path.suffix == ".swift" or (
                folder == "WWP" and (
                    re.fullmatch(r"scene[0-9]+\.(mp4|srt)", path.name)
                    or ("Assets.xcassets" in path.parts and
                        (path.name == "Contents.json" or path.suffix in {".png", ".jpg"}))
                )
            ):
                yield path
    project = root / "WWP.xcodeproj"
    yield project / "project.pbxproj"
    yield from (project / "xcshareddata/xcschemes").glob("*.xcscheme")
    for pattern in ("MobileInfo.plist", "*Checks.swift", "test-online.mjs", "test-interrupted-swipes.py",
                    "test-upgrade-resume.py", "test-brightness.py", "test_ios_delivery.py", "verify-ios-delivery.py", "renew-ios.py", "sign-snapshot-ios.py", "snapshot-ios.py"):
        yield from root.glob(pattern)


def freeze(root, archive):
    paths = sorted(inputs(root), key=lambda path: path.relative_to(root).as_posix())
    if archive.exists():
        raise FileExistsError(archive)
    # Only expose a closed, readable archive. A concurrent publisher must win
    # without being overwritten, even if it finishes after the initial check.
    with tempfile.TemporaryDirectory(dir=archive.parent, prefix=".freeze-") as tmp:
        staged = Path(tmp) / archive.name
        with zipfile.ZipFile(staged, "x") as output:
            for path in paths:
                if path.resolve() != path or not path.is_file():
                    raise ValueError(f"Expected regular source file: {path}")
                entry = zipfile.ZipInfo("apps/apple/" + path.relative_to(root).as_posix())
                entry.create_system = 3
                entry.external_attr = 0o100644 << 16
                output.writestr(entry, path.read_bytes(), compress_type=zipfile.ZIP_DEFLATED)
        with zipfile.ZipFile(staged) as source:
            bad = source.testzip()
            if bad is not None:
                raise ValueError(f"Unreadable snapshot entry: {bad}")
        digest = hashlib.sha256(staged.read_bytes()).hexdigest()
        if os.name == "nt":
            staged.rename(archive)
        else:
            os.link(staged, archive)
        return digest


def verify_online_bundle(app, info):
    samples = [path.name for path in app.rglob("*") if path.suffix.lower() in {".mp4", ".srt"}]
    if samples:
        raise ValueError(f"Unexpected local media in online app: {samples}")
    for key in ("CFBundleIcons", "CFBundleIcons~ipad"):
        icon = info.get(key, {}).get("CFBundlePrimaryIcon", {})
        if icon.get("CFBundleIconName") != "AppIcon" or not icon.get("CFBundleIconFiles"):
            raise ValueError(f"Missing primary app icon for {key}")


def build_release(work):
    derived = work / "build"
    # Keep release products and build logs at stable paths for signing and
    # diagnosis. Only the scratch directory created by this invocation expires.
    with tempfile.TemporaryDirectory(dir=work, prefix=".xcode-") as scratch:
        cache = Path(scratch)
        try:
            subprocess.run(["xcodebuild", "-project", "apps/apple/WWP.xcodeproj", "-scheme", "WWP",
                            "-configuration", "Release", "-destination", "generic/platform=iOS",
                            "-derivedDataPath", cache, "COMPILER_INDEX_STORE_ENABLE=NO", "CODE_SIGNING_ALLOWED=NO", "build"],
                           cwd=work, check=True)
        finally:
            for relative in ("Logs", "Build/Products"):
                source = cache / relative
                if source.is_dir():
                    target = derived / relative
                    target.parent.mkdir(parents=True, exist_ok=True)
                    source.rename(target)
    return derived / "Build/Products/Release-iphoneos/WWP.app"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--compile", action="store_true")
    parser.add_argument("--work-root", type=Path, default=LOCAL / "apple",
                        help="Parent directory for the frozen Xcode build. Use the same root for signing.")
    args = parser.parse_args()
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+)*", args.version) or not args.build.isdecimal():
        parser.error("Invalid version or build")
    if args.compile and platform.system() != "Darwin":
        parser.error("Compiling requires macOS and Xcode")
    name = f"WWP-iOS-{args.version}-{args.build}"
    delivery = LOCAL / "delivery"
    delivery.mkdir(parents=True, exist_ok=True)
    archive = delivery / (name + "-source.zip")
    digest = freeze(APPLE, archive)
    print(digest, archive.name, flush=True)
    if not args.compile:
        return
    work = args.work_root.resolve() / name
    work.mkdir(parents=True, exist_ok=False)
    with zipfile.ZipFile(archive) as source:
        source.extractall(work)
    app = build_release(work)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (args.version, args.build):
        raise ValueError("Build metadata differs from requested snapshot")
    verify_online_bundle(app, info)
    (app / MARKER).write_bytes((digest + "\n").encode("ascii"))
    print(app)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as exc:
        sys.exit(f"Snapshot failed: {exc}")
