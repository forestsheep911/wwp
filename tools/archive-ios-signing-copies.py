"""Archive duplicate WWP signing outputs. Originals and delivery packages stay in place."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import shutil
import zipfile


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def duplicates(data, builds):
    delivery = data / "delivery"
    if delivery.resolve() != delivery:
        raise ValueError("Expected canonical delivery directory")
    sums = set((delivery / "SHA256SUMS").read_text().splitlines())
    for number in sorted(set(builds)):
        folder = data / "apple" / f"signed{number}"
        if folder.resolve() != folder:
            raise ValueError("Unexpected signing directory link")
        signed = set((folder / "SHA256SUMS").read_text().splitlines())
        matched = False
        for path in sorted(folder.iterdir()):
            if not re.fullmatch(rf"WWP-iOS-[0-9.]+-{number}-(?:source\.zip|signed-[0-9]+\.ipa)", path.name):
                continue
            other = delivery / path.name
            if any(p.is_symlink() or not p.is_file() for p in (path, other)):
                raise ValueError(f"Missing or linked file: {path.name}")
            checksum = digest(path)
            row = f"{checksum}  {path.name}"
            if row not in sums or row not in signed or digest(other) != checksum:
                raise ValueError(f"Cannot confirm duplicate: {path.name}")
            matched = True
            yield path, checksum
        if not matched:
            raise ValueError(f"No signing outputs for {number}")


def write_new(target, content):
    with target.open("xb") as stream:
        stream.write(content)
        stream.flush()
        os.fsync(stream.fileno())
    if target.read_bytes() != content:
        raise ValueError(f"Readback failed: {target}")


def archive(data, builds, destination, index):
    if index.exists() or index.is_symlink():
        raise ValueError("Choose a new local index")
    records = list(duplicates(data, builds))
    if not records:
        raise ValueError("No files selected")
    destination.mkdir()
    lines = []
    for source, checksum in records:
        target = destination / source.name
        with source.open("rb") as src, target.open("xb") as out:
            shutil.copyfileobj(src, out, 1024 * 1024)
            out.flush()
            os.fsync(out.fileno())
        if digest(target) != checksum:
            raise ValueError(f"Readback failed: {target.name}")
        with zipfile.ZipFile(target) as package:
            if not package.namelist() or package.testzip() is not None:
                raise ValueError(f"Invalid package: {target.name}")
        lines.append(f"{checksum}  {source.relative_to(data).as_posix()}\n")
    contents = "".join(lines).encode("ascii")
    write_new(destination / "RESTORE.sha256", contents)
    write_new(index, contents)
    print(len(records), "files verified", digest(index))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("destination", type=Path, help="New archive folder under an existing directory")
    parser.add_argument("index", type=Path, help="New local restore index")
    parser.add_argument("builds", nargs="+", type=int)
    archive(Path(__file__).resolve().parents[1] / ".local-data", **vars(parser.parse_args()))
