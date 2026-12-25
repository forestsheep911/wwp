"""Restore archived WWP package copies to a new staging folder on macOS or Windows."""
import argparse
import hashlib
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import tempfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def restore(index, archive, staging, names):
    if not names or staging.exists() or staging.is_symlink():
        raise ValueError("Select package filenames and a new staging directory")
    manifest = index.read_bytes()
    if manifest != (archive / "RESTORE.sha256").read_bytes():
        raise ValueError("Restore index differs from NAS")
    selected = {}
    for line in manifest.decode("utf-8").splitlines():
        checksum, member = line.split("  ", 1)
        if not re.fullmatch(r"[a-f0-9]{64}", checksum) or not re.fullmatch(
            r"(delivery|apple/signed[0-9]+)/WWP-[a-zA-Z0-9.-]+\.(ipa|zip)", member
        ):
            raise ValueError("Invalid restore record")
        path = PurePosixPath(member)
        if path.name in names:
            selected.setdefault(path.name, []).append((path, checksum))
    if set(names) != selected.keys():
        raise ValueError("Unknown package in selection")
    with tempfile.TemporaryDirectory(dir=staging.parent) as temp:
        root = Path(temp) / "packages"
        for name, records in selected.items():
            source = archive / name
            if source.is_symlink() or not source.is_file():
                raise ValueError(f"Invalid package: {name}")
            for member, expected in records:
                target = root / member
                target.parent.mkdir(parents=True, exist_ok=True)
                with source.open("rb") as src, target.open("xb") as out:
                    shutil.copyfileobj(src, out, 1024 * 1024)
                    out.flush()
                    os.fsync(out.fileno())
                if digest(target) != expected:
                    raise ValueError(f"Package checksum mismatch: {name}")
                with (target.parent / "SHA256SUMS").open("a", encoding="ascii", newline="\n") as sums:
                    sums.write(f"{expected}  {name}\n")
                source = target
        root.rename(staging)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("index", type=Path, help="Trusted local RESTORE.sha256 copy")
    parser.add_argument("archive", type=Path, help="Mounted package directory")
    parser.add_argument("staging", type=Path, help="New directory in an existing local folder")
    parser.add_argument("names", nargs="+", help="Exact package filenames without paths")
    restore(**vars(parser.parse_args()))
