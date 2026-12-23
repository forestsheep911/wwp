"""Sign a frozen Release with verified prior WWP profiles. Does not renew or install."""
import argparse
import hashlib
from datetime import datetime, timedelta, timezone
from pathlib import Path
import platform
import plistlib
import re
import runpy
import shutil
import sys
import tempfile
from types import SimpleNamespace

HERE = Path(__file__).resolve().parent
renew = SimpleNamespace(**runpy.run_path(str(HERE / "renew-ios.py")))
verify = renew.verify
snapshot = SimpleNamespace(**runpy.run_path(str(HERE / "snapshot-ios.py")))


def validate(app, archive, version, build):
    verify.check_source(app, archive, True)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    verify.require((info["CFBundleIdentifier"], info["CFBundleShortVersionString"], info["CFBundleVersion"])
                   == (verify.BUNDLE, version, build), "Wrong app or snapshot version")
    verify.require(not (app / "embedded.mobileprovision").exists() and not (app / "_CodeSignature").exists(),
                   "Expected unsigned Release")
    snapshot.verify_online_bundle(app, info)


def select_profiles(devices, candidates, signers, minimum):
    # candidates are in archive-name order. Preserve that order for package
    # numbering, but never let a shorter-lived profile claim a device first.
    selected = {}
    for device, (model, _) in devices.items():
        matching = [(index, choice) for index, (ids, choice) in enumerate(candidates) if device in ids]
        verify.require(matching, f"Missing baseline device coverage for {model}")
        index, (expiry, _, signer) = max(matching, key=lambda item: (item[1][0], item[1][2] in signers))
        verify.require(expiry > minimum, f"Insufficient signing lifetime for {model}")
        verify.require(signer in signers, f"Missing local signing identity for longest-lived profile for {model}")
        selected.setdefault(index, set()).add(device)
    return [(candidates[i][1], selected[i]) for i in sorted(selected)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--profiles-from", nargs=2, required=True, metavar=("VERSION", "BUILD"))
    parser.add_argument("--baseline-delivery", type=Path, default=verify.DELIVERY)
    parser.add_argument("--model", action="append", required=True)
    parser.add_argument("--min-hours", type=int, default=24)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--work-root", type=Path, default=snapshot.LOCAL / "apple",
                        help="Parent directory for the frozen Xcode build. Use the same root for signing.")
    args = parser.parse_args()
    verify.require(platform.system() == "Darwin", "Requires macOS and Xcode")
    old_version, old_build = args.profiles_from
    for version, build in [(args.version, args.build), (old_version, old_build)]:
        verify.require(re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", version) and re.fullmatch("[0-9]+", build),
                       "Invalid version or build")
    verify.require(int(args.build) > int(old_build) and args.min_hours >= 0, "Expected newer build and valid lifetime")
    verify.require(not args.output.exists() and not args.output.is_symlink(), "Output must be a new directory")
    args.require_source = True
    old = SimpleNamespace(version=old_version, build=old_build, min_hours=args.min_hours, require_source=True)
    prefix = f"WWP-iOS-{args.version}-{args.build}"
    app = args.work_root.resolve() / prefix / "build/Build/Products/Release-iphoneos/WWP.app"
    archive = verify.DELIVERY / (prefix + "-source.zip")
    validate(app, archive, args.version, args.build)
    with tempfile.TemporaryDirectory(dir=args.output.parent, prefix="wwp-sign-") as folder:
        work = Path(folder)
        devices = verify.select_devices(verify.paired_devices(work), args.model)
        dest = work / "delivery"
        dest.mkdir()
        shutil.copyfile(archive, dest / archive.name)
        renew.record(dest, dest / archive.name)
        identity = None
        candidates = []
        signers = verify.local_signers()
        for index, ipa in enumerate(sorted(args.baseline_delivery.glob(f"WWP-iOS-{old_version}-{old_build}-*.ipa"))):
            root = work / f"old-{index}"
            ids, signed, expiry = verify.check_package(ipa, root, old, None)
            verify.require(identity is None or identity == signed, "Inconsistent signing identities")
            identity = signed
            signer = hashlib.sha1((root / "cert0").read_bytes(), usedforsecurity=False).hexdigest().upper()
            profile = root / "Payload/WWP.app/embedded.mobileprovision"
            candidates.append((ids, (expiry, profile, signer)))
        minimum = datetime.now(timezone.utc) + timedelta(hours=args.min_hours)
        groups = select_profiles(devices, candidates, signers, minimum)
        for count, (choice, members) in enumerate(groups, 1):
            original = choice[1].parent
            renew.package(args, work, dest, original, identity, choice, members, count, snapshot=app)
        verify.main([args.version, args.build, "--delivery", str(dest), "--require-source",
                     "--upgrade-from", old_version, old_build, "--check-archives",
                     "--baseline-delivery", str(args.baseline_delivery),
                     "--min-hours", str(args.min_hours), "--expect", str(len(devices)),
                     *(arg for model in args.model for arg in ("--model", model))])
        dest.rename(args.output)
        print("Signed", len(groups), "packages without extending profile expiry")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, plistlib.InvalidFileException) as error:
        sys.exit(f"Signing failed: {error}")
