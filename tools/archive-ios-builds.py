"""Copy explicitly selected frozen iOS build directories, then verify every member. Never deletes."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import re
import tarfile

ROOT = Path(__file__).resolve().parents[1] / ".local-data"


def digest(stream):
    return hashlib.file_digest(stream, "sha256").hexdigest()


def sha(path):
    with path.open("rb") as stream:
        return digest(stream)


def inventory(folder):
    result = {}
    for path in sorted([folder, *folder.rglob("*")]):
        if path.is_symlink() or not (path.is_file() or path.is_dir()):
            raise ValueError(f"Unexpected link or special file: {path}")
        result[path.relative_to(ROOT).as_posix()] = sha(path) if path.is_file() else None
    return result


def verify(archive, files):
    remaining = files.copy()
    with tarfile.open(archive, "r|gz", bufsize=1024 * 1024) as source:
        for member in source:
            expected = remaining.pop(member.name)
            if member.isdir() and expected is None:
                continue
            if not member.isfile() or digest(source.extractfile(member)) != expected:
                raise ValueError(f"Invalid member: {member.name}")
    if remaining:
        raise ValueError("Missing archive entries")


def copy_build(number, destination):
    apple = ROOT / "apple"
    folder, = apple.glob(f"WWP-iOS-*-{number}/build")
    name = folder.parent.name
    if not re.fullmatch(r"WWP-iOS-[0-9.]+-\d+", name) or folder.resolve() != folder:
        raise ValueError("Invalid build directory")
    info = plistlib.loads((folder / "Build/Products/Release-iphoneos/WWP.app/Info.plist").read_bytes())
    if info["CFBundleVersion"] != str(number) or name != f"WWP-iOS-{info['CFBundleShortVersionString']}-{number}":
        raise ValueError("Version mismatch")
    signed = apple / f"signed{number}"
    packages = {}
    for line in (signed / "SHA256SUMS").read_text().splitlines():
        checksum, package = line.split(maxsplit=1)
        if not package.startswith(name + "-") or Path(package).name != package:
            raise ValueError("Unexpected package name")
        if sha(signed / package) != checksum or sha(ROOT / "delivery" / package) != checksum:
            raise ValueError("Delivery mismatch")
        packages[package] = checksum
    if name + "-source.zip" not in packages or not any(p.endswith(".ipa") for p in packages):
        raise ValueError("Incomplete delivery")
    files = inventory(folder)
    target = destination / (name + "-build.tar.gz")
    if not target.exists():
        partial = target.with_suffix(".gz.partial")
        with tarfile.open(partial, "x:gz", compresslevel=1, dereference=True) as output:
            output.add(folder, arcname=folder.relative_to(ROOT).as_posix())
        verify(partial, files)
        partial.rename(target)
    else:
        verify(target, files)
    record = dict(build=number, directory=folder.relative_to(ROOT).as_posix(),
                  archive=target.name, sha256=sha(target), size=target.stat().st_size,
                  packages=packages, files=files)
    index = target.with_suffix(".json")
    if not index.exists():
        with index.open("x") as stream:
            json.dump(record, stream, indent=2, sort_keys=True)
    if json.loads(index.read_text()) != record:
        raise ValueError("Manifest mismatch")
    print(number, record["sha256"], record["size"], len(files), target.name, flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path)
    parser.add_argument("builds", nargs="+", type=int)
    args = parser.parse_args()
    if not args.destination.is_dir() or args.destination.resolve().is_relative_to(ROOT):
        parser.error("Select an existing directory outside .local-data")
    failed = False
    for build in args.builds:
        try:
            copy_build(build, args.destination)
        except (OSError, ValueError, KeyError, tarfile.TarError) as error:
            failed = True
            print("SKIP", build, error, flush=True)
    if failed:
        raise SystemExit(1)
