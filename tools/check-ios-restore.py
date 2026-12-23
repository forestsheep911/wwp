"""Test restoring one iOS build to a temporary directory using a trusted local index."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import tarfile
import tempfile


def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def compare(root, record):
    expected = record["files"]
    folder = root / record["directory"]
    seen = set()
    extra, changed, metadata = [], [], []
    for path in (folder, *folder.rglob("*")):
        key = path.relative_to(root).as_posix()
        if path.is_symlink() or not (path.is_dir() or path.is_file()):
            changed.append(key)
        elif key in expected:
            seen.add(key)
            if (None if path.is_dir() else checksum(path)) != expected[key]:
                changed.append(key)
        elif (path.is_file() and path.name.startswith("._") and len(path.name) > 2
              and path.with_name(path.name[2:]).relative_to(root).as_posix() in expected):
            with path.open("rb") as stream:
                if stream.read(8) == bytes.fromhex("0005160700020000"):
                    metadata.append(key)
                else:
                    extra.append(key)
        else:
            extra.append(key)
    missing = sorted(expected.keys() - seen)
    print(f"Indexed {len(expected)}, AppleDouble {len(metadata)}, missing {len(missing)}, "
          f"changed {len(changed)}, unexpected {len(extra)}")
    if missing or changed or extra:
        raise ValueError(f"Restore differs: {missing[:3]}, {changed[:3]}, {extra[:3]}")


def check(index, archive_dir, number, scratch):
    hashes = {}
    for line in index.read_text().splitlines():
        digest, name = line.split(maxsplit=1)
        if name != Path(name).name or name in hashes:
            raise ValueError("Invalid index entry")
        hashes[name] = digest
    name, = [n for n in hashes if n.endswith(f"-{number}-build.tar.gz")]
    archive = archive_dir / name
    manifest = archive.with_suffix(".json")
    for path in (archive, manifest):
        if checksum(path) != hashes[path.name]:
            raise ValueError(f"Checksum mismatch: {path.name}")
    record = json.loads(manifest.read_text())
    folder = "apple/" + name.removesuffix("-build.tar.gz") + "/build"
    if (record["build"] != number or record["directory"] != folder or
            record["archive"] != name or record["sha256"] != hashes[name]):
        raise ValueError("Manifest mismatch")
    print(f"Verified {name} and manifest")
    with tempfile.TemporaryDirectory(dir=scratch, prefix=f"restore-check-{number}-") as tmp:
        root = Path(tmp)
        with tarfile.open(archive, "r:gz") as source:
            for member in source:
                if (member.name not in record["files"] or not (member.isfile() or member.isdir())
                        or not (member.name == folder or member.name.startswith(folder + "/"))):
                    raise ValueError(f"Unexpected member: {member.name}")
                source.extract(member, root, filter="data")
        compare(root, record)
        app = root / folder / "Build/Products/Release-iphoneos/WWP.app"
        info = plistlib.loads((app / "Info.plist").read_bytes())
        if info["CFBundleVersion"] != str(number) or not (app / "WWP").is_file():
            raise ValueError("Wrong build")
        if os.name == "posix" and not (app / "WWP").stat().st_mode & 0o111:
            raise ValueError("Executable mode missing")
        print("Verified build", number)
    print("Restore check complete")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path)
    parser.add_argument("archive_dir", type=Path)
    parser.add_argument("build", type=int)
    parser.add_argument("--scratch", type=Path, required=True)
    args = parser.parse_args()
    check(args.index, args.archive_dir, args.build, args.scratch)
