"""Re-sign verified WWP device builds locally. Never register or install devices."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
from pathlib import Path
import platform
import plistlib
import re
import runpy
import shutil
import sys
import tempfile
from types import SimpleNamespace

verify = SimpleNamespace(**runpy.run_path(str(Path(__file__).with_name("verify-ios-delivery.py"))))


def plan(devices, identity, deadlines, profiles, signers):
    best = {}
    for path, profile in profiles:
        match = verify.profile_signer(profile, identity, signers)
        if not match:
            continue
        expiry, signer = match
        for device in devices.keys() & set(profile.get("ProvisionedDevices", [])):
            if expiry > deadlines[device] and (device not in best or expiry > best[device][0]):
                best[device] = expiry, path, signer
    missing = [model for device, (model, _) in devices.items() if device not in best]
    verify.require(not missing, "No qualifying profile for " + ", ".join(missing))
    groups = {}
    for device, choice in best.items():
        groups.setdefault(choice, set()).add(device)
    return groups


def package(args, work, dest, original, identity, choice, members, index, *, snapshot=None):
    expiry, path, signer = choice
    payload = work / str(index) / "Payload"
    app = payload / "WWP.app"
    payload.mkdir(parents=True)
    verify.run("ditto", snapshot if snapshot is not None else original, app)
    rights = verify.run("codesign", "-d", "--xml", "--entitlements", "-", original)
    entitlements = payload.parent / "rights.plist"
    entitlements.write_bytes(rights)
    shutil.copyfile(path, app / "embedded.mobileprovision")
    # A renewal of the same build can have a different deadline on each device.
    info = app / "Info.plist"
    metadata = plistlib.loads(info.read_bytes())
    metadata["WWPSigningExpiry"] = int(expiry.timestamp())
    info.write_bytes(plistlib.dumps(metadata, fmt=plistlib.FMT_BINARY))
    verify.run("codesign", "--force", "--sign", signer, "--entitlements", entitlements,
               "--generate-entitlement-der", app)
    label = "signed" if snapshot is not None else "renewed"
    ipa = dest / f"WWP-iOS-{args.version}-{args.build}-{label}-{index}.ipa"
    verify.run("ditto", "-c", "-k", "--keepParent", payload, ipa)
    record(dest, ipa)
    test = payload.parent / "verify"
    ids, signed, deadline = verify.check_package(ipa, test, args, datetime.now(timezone.utc))
    updated = test / "Payload" / "WWP.app"
    actual = verify.run("codesign", "-d", "--xml", "--entitlements", "-", updated)
    verify.require(identity == signed and plistlib.loads(actual) == plistlib.loads(rights),
                   "Signed entitlements changed")
    verify.require(deadline == expiry and members <= ids, "Profile lifetime or coverage changed")


def record(dest, file):
    with (dest / "SHA256SUMS").open("a", encoding="ascii") as manifest:
        manifest.write(hashlib.sha256(file.read_bytes()).hexdigest() + "  " + file.name + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--model", action="append", required=True)
    parser.add_argument("--delivery", type=Path, default=verify.DELIVERY)
    parser.add_argument("--min-hours", type=int, default=24)
    installed = parser.add_mutually_exclusive_group()
    installed.add_argument("--check-installed", action="store_true",
                           help="Require every target to have this exact version and build before publishing")
    installed.add_argument("--upgrade-from", nargs=2, metavar=("VERSION", "BUILD"),
                           help="Also check installed versions and archived upgrade identity before publishing")
    parser.add_argument("--check-archives", action="store_true",
                        help="During an upgrade rehearsal, compare archived packages without querying installed apps")
    parser.add_argument("--model-baseline", nargs=3, action="append", default=[],
                        metavar=("MODEL", "VERSION", "BUILD"),
                        help="Override --upgrade-from for one selected model (repeatable)")
    parser.add_argument("--baseline-delivery", type=Path,
                        help="Trusted upgrade baseline directory (defaults to --delivery)")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--rehearse", action="store_true", help="Test signing in temporary storage without extending expiry")
    mode.add_argument("--output", type=Path, help="New directory for strictly later profiles only")
    args = parser.parse_args()
    if args.check_archives and not (args.rehearse and args.upgrade_from):
        parser.error("--check-archives requires --rehearse and --upgrade-from VERSION BUILD")
    if args.model_baseline and not args.upgrade_from:
        parser.error("--model-baseline requires --upgrade-from VERSION BUILD")
    if args.baseline_delivery and not args.upgrade_from:
        parser.error("--baseline-delivery requires --upgrade-from VERSION BUILD")
    args.require_source = True
    verify.require(platform.system() == "Darwin", "Requires macOS with Xcode")
    verify.require(re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", args.version) and args.build.isdecimal()
                   and args.min_hours >= 0, "Invalid version, build or lifetime")
    if args.output:
        verify.require(not args.output.exists(), "Output must be a new directory")
    prefix = f"WWP-iOS-{args.version}-{args.build}-"
    with tempfile.TemporaryDirectory(prefix="wwp-renew-", dir=args.output.parent if args.output else None) as folder:
        work = Path(folder)
        devices = verify.select_devices(verify.paired_devices(work), args.model)
        baseline = {}
        identity = None
        sources = {}
        profiles = []
        for i, ipa in enumerate(sorted(args.delivery.glob(prefix + "*.ipa"))):
            root = work / f"old-{i}"
            ids, signed, expiry = verify.check_package(ipa, root, args, None)
            verify.require(identity is None or identity == signed, "Inconsistent archived identities")
            identity = signed
            original = root / "Payload" / "WWP.app"
            if args.rehearse:
                path = original / "embedded.mobileprovision"
                profiles.append((path, plistlib.loads(verify.run("security", "cms", "-D", "-i", path))))
            for device in ids.intersection(devices):
                if device not in baseline or expiry > baseline[device]:
                    baseline[device] = expiry
                    sources[device] = original
        verify.require(baseline.keys() == devices.keys(), "Missing baseline coverage")
        minimum = datetime.now(timezone.utc) + timedelta(hours=args.min_hours)
        deadlines = {d: minimum if args.rehearse else max(minimum, expiry) for d, expiry in baseline.items()}
        groups = plan(devices, identity, deadlines, profiles if args.rehearse else verify.local_profiles(),
                      verify.local_signers())
        dest = work / "delivery"
        dest.mkdir()
        archive = dest / (prefix + "source.zip")
        shutil.copyfile(args.delivery / archive.name, archive)
        record(dest, archive)
        index = 0
        for choice, members in sorted(groups.items()):
            for original in sorted({sources[d] for d in members}):
                index += 1
                subset = {d for d in members if sources[d] == original}
                package(args, work, dest, original, identity, choice, subset, index)
        if args.upgrade_from or args.check_installed:
            check = ["--check-installed"] if args.check_installed else [
                "--baseline-delivery", str(args.baseline_delivery or args.delivery),
                "--upgrade-from", *args.upgrade_from,
                "--check-archives" if args.check_archives else "--check-before-upgrade",
                *(["--require-extension"] if args.output else []),
                *(value for entry in args.model_baseline for value in ("--model-baseline", *entry))]
            verify.main([args.version, args.build, "--delivery", str(dest), *check,
                         "--min-hours", str(args.min_hours), "--require-source",
                         "--expect", str(len(devices)),
                         *(arg for model in args.model for arg in ("--model", model))])
        if args.output:
            dest.rename(args.output)
        print("Renewal verified" if args.output else "Rehearsal only, no delivery written",
              index, "packages for", len(devices), "devices")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, plistlib.InvalidFileException) as error:
        sys.exit(f"Renewal failed: {error}")
