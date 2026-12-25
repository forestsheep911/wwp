"""Read-only preflight for locally signed WWP development IPAs on macOS."""
import argparse
import hashlib
import json
import platform
import plistlib
import re
import ssl
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone
from pathlib import Path
from xml.parsers.expat import ExpatError

DELIVERY = Path(__file__).resolve().parents[2] / ".local-data" / "delivery"
BUNDLE = "com.boccaro.wwp"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def run(*args):
    result = subprocess.run(args, capture_output=True)
    require(result.returncode == 0, f"{args[0]} {args[1]} failed")
    return result.stdout


def image_ids(path):
    output = run("xcrun", "dwarfdump", "--uuid", path).decode()
    rows = re.findall(r"^UUID: ([0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}) \(([^)]+)\)", output, re.M)
    require(rows and len({arch for _, arch in rows}) == len(rows), "Missing or ambiguous image UUIDs")
    return {arch: uuid.upper() for uuid, arch in rows}


def check_symbols(app, symbols):
    require(symbols.is_dir() and symbols.name == "WWP.app.dSYM", "Expected WWP.app.dSYM")
    dwarf = symbols / "Contents/Resources/DWARF/WWP"
    require(dwarf.is_file(), "Missing WWP debug symbols")
    ids = image_ids(app / "WWP")
    require(ids == image_ids(dwarf), "Debug symbols do not match the signed WWP executable")
    print("PASS WWP debug symbols", *sorted(ids))


def paired_devices(root):
    report = root / "devices.json"
    run("xcrun", "devicectl", "list", "devices", "--json-output", report)
    devices = {}
    for entry in json.loads(report.read_bytes())["result"]["devices"]:
        hardware = entry["hardwareProperties"]
        if (hardware.get("platform") == "iOS" and hardware.get("reality") == "physical"
                and entry["connectionProperties"].get("pairingState") == "paired"):
            devices[hardware["udid"]] = (hardware["productType"],
                                         entry["connectionProperties"].get("tunnelState"))
    return devices


def select_devices(devices, models):
    if not models:
        return devices
    require(len(set(models)) == len(models), "Duplicate target model")
    selected = {}
    for model in models:
        matches = {key: value for key, value in devices.items() if value[0] == model}
        require(len(matches) == 1, f"Expected one paired device for {model}, found {len(matches)}")
        selected.update(matches)
    return selected


def installed_version(udid, state, version, build):
    if state == "unavailable":
        return "offline", "unavailable"
    # A disconnected local-network tunnel can be opened by a read-only query.
    try:
        for limit in (10, 20):
            try:
                result = subprocess.run([
                    "xcrun", "devicectl", "device", "info", "apps", "--device", udid,
                    "--bundle-id", BUNDLE, "--quiet", "--json-output", "-", "--timeout", str(limit)
                ], capture_output=True, timeout=limit + 5)
            except subprocess.TimeoutExpired:
                continue
            if not result.returncode:
                break
            # devicectl may hit its own deadline before Python's process timeout.
            # Never include raw diagnostics in reports; they can identify the device.
            diagnostics = (result.stderr or b"") + b" " + (result.stdout or b"")
            normalized = diagnostics.lower()
            if b"device was still locked" in normalized or b"has not been unlocked recently" in normalized:
                return "unverified", "unlock device and retry"
            if b"timed out" not in normalized:
                return "unverified", "device query failed"
        else:
            return "unverified", "device query timed out twice"
        report = json.loads(result.stdout)["result"]
        apps = report["apps"]
        if not isinstance(apps, list) or report.get("matchingBundleIdentifier") != BUNDLE:
            return "unverified", "unexpected app report"
        if not apps:
            return "missing", "WWP not found"
        if len(apps) != 1 or apps[0]["bundleIdentifier"] != BUNDLE:
            return "unverified", "unexpected app identity"
        actual, revision = apps[0]["version"], apps[0]["bundleVersion"]
        if not (re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", actual) and revision.isdecimal()):
            return "unverified", "invalid version metadata"
        status = "matched" if (actual, revision) == (version, build) else "different"
        return status, f"{actual} ({revision})"
    except (ValueError, KeyError, TypeError, AttributeError, OSError):
        return "unverified", "unreadable device response"


def check_installed(devices, version, build):
    check_versions(devices, {device: (version, build) for device in devices})


def check_versions(devices, expected):
    counts = dict.fromkeys(("matched", "different", "missing", "offline", "unverified"), 0)
    for udid, (model, state) in devices.items():
        status, detail = installed_version(udid, state, *expected[udid])
        counts[status] += 1
        print(f"{model}  {status}  {detail}")
    print("Installed " + " ".join(f"{key}={value}" for key, value in counts.items()))
    if counts["matched"] != len(devices):
        sys.exit(2)


def check_source(app, archive, required):
    marker = app / "WWPSource.sha256"
    if not required and not marker.exists() and not archive.exists():
        return
    require(marker.is_file() and archive.is_file(), "Missing source archive or signed marker")
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    require(marker.read_bytes() == (digest + "\n").encode("ascii"), "Source snapshot mismatch")
    print(f"Verified source {archive.name} {digest[:12]}")


def signing_identity(signed):
    app = signed["application-identifier"]
    groups = signed.get("keychain-access-groups", [app])
    require(isinstance(groups, list) and groups and all(isinstance(g, str) and g for g in groups),
            "Invalid keychain access groups")
    return app, signed["com.apple.developer.team-identifier"], tuple(groups)


def permits_development_identity(profile, identity):
    app, team, groups = identity
    platforms = profile.get("Platform")
    ent = profile.get("Entitlements")
    if not isinstance(platforms, list) or "iOS" not in platforms or not isinstance(ent, dict):
        return False
    if (ent.get("application-identifier") != app or ent.get("com.apple.developer.team-identifier") != team
            or ent.get("get-task-allow") is not True):
        return False
    allowed = ent.get("keychain-access-groups")
    if not isinstance(allowed, list) or not all(isinstance(entry, str) for entry in allowed):
        return False
    return all(any(group == grant or (grant.endswith(".*") and group.startswith(grant[:-1]))
                   for grant in allowed) for group in groups)


def signer_expiry(cert):
    result = subprocess.run(["openssl", "x509", "-inform", "DER", "-noout", "-enddate"],
                            input=cert, capture_output=True, timeout=10)
    require(result.returncode == 0 and result.stdout.startswith(b"notAfter="),
            "Cannot read signing certificate expiry")
    value = result.stdout.decode("ascii").strip().split("=", 1)[1]
    return datetime.fromtimestamp(ssl.cert_time_to_seconds(value), timezone.utc)


def profile_signer(profile, identity, signers):
    if not permits_development_identity(profile, identity):
        return None
    # Match the fingerprint format printed by security find-identity.
    matches = []
    for cert in profile.get("DeveloperCertificates", []):
        fingerprint = hashlib.sha1(cert, usedforsecurity=False).hexdigest().upper()
        if fingerprint in signers:
            matches.append((signer_expiry(cert), fingerprint))
    if not matches:
        return None
    latest, signer = max(matches)
    return min(profile["ExpirationDate"].replace(tzinfo=timezone.utc), latest), signer


def renewal_candidates(profile, identity, signers, deadlines):
    match = profile_signer(profile, identity, signers)
    if not match:
        return {}
    expiry, _ = match
    return {device: expiry for device in profile.get("ProvisionedDevices", [])
            if device in deadlines and expiry > deadlines[device]}


def local_profiles():
    # Xcode shares this cache across apps. A broken unrelated entry must not
    # hide a later valid candidate. Embedded IPA profiles remain mandatory.
    skipped = 0
    for subdir in ("Developer/Xcode/UserData/Provisioning Profiles", "MobileDevice/Provisioning Profiles"):
        for path in sorted((Path.home() / "Library" / subdir).glob("*.mobileprovision")):
            try:
                profile = plistlib.loads(run("security", "cms", "-D", "-i", path))
            except (ValueError, plistlib.InvalidFileException, ExpatError):
                skipped += 1
                continue
            if isinstance(profile, dict) and "ProvisionedDevices" not in profile:
                continue  # Distribution profiles without a device list cannot qualify.
            if (not isinstance(profile, dict) or not isinstance(profile.get("ExpirationDate"), datetime)
                    or not isinstance(profile.get("DeveloperCertificates"), list)
                    or not all(isinstance(cert, bytes) for cert in profile["DeveloperCertificates"])
                    or not isinstance(profile["ProvisionedDevices"], list)
                    or not all(isinstance(device, str) for device in profile["ProvisionedDevices"])):
                skipped += 1
                continue
            yield path, profile
    if skipped:
        print(f"Skipped {skipped} unreadable or malformed local profiles", file=sys.stderr)


def local_signers():
    listing = run("security", "find-identity", "-v", "-p", "codesigning").decode()
    return set(re.findall(r"(?m)^\s*\d+\) ([0-9A-F]{40}) ", listing.upper()))


def check_renewal(devices, identity, deadlines):
    signers = local_signers()
    best = {}
    for _, profile in local_profiles():
        for device, expiry in renewal_candidates(profile, identity, signers, deadlines).items():
            best[device] = max(best.get(device, expiry), expiry)
    for device, (model, _) in devices.items():
        result = best[device].astimezone().isoformat(timespec="seconds") if device in best else "no later local profile"
        print(f"{model}  renewal candidate: {result}")
    if len(best) != len(devices):
        sys.exit(2)


def check_displayed_expiry(info, deadline):
    if "WWPSigningExpiry" not in info and int(info["CFBundleVersion"]) < 582:
        return
    value = info.get("WWPSigningExpiry")
    require(type(value) is int and value == int(deadline.timestamp()), "Signing expiry label mismatch")


def check_package(ipa, root, args, now):
    with ipa.open("rb") as source:
        checksum = hashlib.sha256()
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            checksum.update(chunk)
        digest = checksum.hexdigest()
    records = [line.split()[0] for line in (ipa.parent / "SHA256SUMS").read_text().splitlines()
               if line.split()[1:] == [ipa.name]]
    require(records and set(records) == {digest}, "Missing, conflicting or invalid SHA256 record")
    run("ditto", "-x", "-k", ipa, root)
    app = root / "Payload" / "WWP.app"
    require(list((root / "Payload").glob("*.app")) == [app], "Unexpected payload")
    run("codesign", "--verify", "--strict", "--deep", app)
    archive = ipa.parent / f"WWP-iOS-{args.version}-{args.build}-source.zip"
    check_source(app, archive, args.require_source)
    info = plistlib.loads((app / "Info.plist").read_bytes())
    require(info["CFBundleIdentifier"] == BUNDLE and info["CFBundleShortVersionString"] == args.version
            and info["CFBundleVersion"] == args.build, "Bundle, version or build mismatch")
    profile = plistlib.loads(run("security", "cms", "-D", "-i", app / "embedded.mobileprovision"))
    expires = profile["ExpirationDate"].replace(tzinfo=timezone.utc)
    print(f"{ipa.name}  profile expires {expires.astimezone().isoformat(timespec='seconds')}")
    if now is not None:  # Historical profiles need not be valid for a fresh install.
        require(expires > now + timedelta(hours=args.min_hours), "Profile expired or below requested lifetime")
    signed = plistlib.loads(run("codesign", "-d", "--xml", "--entitlements", "-", app))
    identity = signing_identity(signed)
    require(signed.get("get-task-allow") is True and permits_development_identity(profile, identity),
            "Embedded profile does not authorize the iOS development identity or keychain groups")
    require(signed["application-identifier"].endswith("." + BUNDLE), "Unexpected application identifier")
    run("codesign", "-d", "--extract-certificates=" + str(root / "cert"), app)
    signer = (root / "cert0").read_bytes()
    require(signer in profile["DeveloperCertificates"], "Signer not in profile")
    deadline = min(expires, signer_expiry(signer))
    check_displayed_expiry(info, deadline)
    print(f"{ipa.name}  effective expiry {deadline.astimezone().isoformat(timespec='seconds')}")
    if now is not None:
        require(deadline > now + timedelta(hours=args.min_hours), "Signer expired or below requested lifetime")
    return set(profile["ProvisionedDevices"]), identity, deadline


def report_packages(devices, coverage, baseline, *, require_extension=False):
    # Multiple profiles can cover the same device. Compare the best available
    # target with the longest archived lifetime for that device's own build.
    for device, (model, _) in devices.items():
        matches = [(expiry, name) for name, (ids, expiry) in coverage.items() if device in ids]
        require(matches, f"No matching profile for {model}")
        best = max(expiry for expiry, _ in matches)
        names = sorted(name for expiry, name in matches if expiry == best)
        stamp = best.astimezone().isoformat(timespec="seconds")
        previous = baseline.get(device)
        if require_extension:
            require(previous is not None, f"Missing renewal baseline for {model}")
            require(best > previous, f"{model} renewal must extend signing lifetime beyond {previous.astimezone().isoformat()}")
        change = ""
        if previous is not None:
            old = previous.astimezone().isoformat(timespec="seconds")
            require(best >= previous, f"{model} upgrade shortens signing lifetime: {old} -> {stamp}")
            change = " (unchanged)" if best == previous else f" (extended from {old})"
        print(f"{model}  {', '.join(names)}  expires {stamp}{change}")


def check_baselines(groups, archived, *, archives_only=False):
    devices = {}
    expected = {}
    for key, subset in groups.items():
        for device, (model, state) in subset.items():
            require(device in archived[key], f"No archived profile for {model} at build {key[1]}")
            devices[device] = (model, state)
            expected[device] = key
    if archives_only:
        for device, (model, _) in devices.items():
            version, build = expected[device]
            print(f"{model}  archived baseline {version} ({build})")
        print("PASS archived coverage only; installed versions not checked")
        return
    check_versions(devices, expected)


def baseline_groups(devices, default, overrides):
    models = [model for model, _ in devices.values()]
    by_model = {}
    for model, version, build in overrides:
        require(models.count(model) == 1, f"Expected one selected device for {model}")
        require(model not in by_model, f"Duplicate baseline for {model}")
        by_model[model] = (version, build)
    groups = {}
    for device, pair in devices.items():
        key = by_model.get(pair[0], tuple(default))
        groups.setdefault(key, {})[device] = pair
    require(tuple(default) in groups, "Unused --upgrade-from baseline")
    return groups


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("build")
    parser.add_argument("--delivery", type=Path, default=DELIVERY)
    parser.add_argument("--model", action="append", help="Check one uniquely paired model, repeat for each target")
    parser.add_argument("--expect", type=int, help="Expected number of selected physical iOS devices")
    parser.add_argument("--min-hours", type=int, default=0)
    parser.add_argument("--require-source", action="store_true", help="Require the matching signed source digest")
    parser.add_argument("--symbols", type=Path, help="Check the Release WWP.app.dSYM against every target IPA")
    checks = parser.add_mutually_exclusive_group()
    checks.add_argument("--check-before-upgrade", action="store_true",
                        help="Check archived coverage, nondecreasing signing lifetime and installed --upgrade-from versions")
    checks.add_argument("--check-archives", action="store_true",
                        help="Check archived coverage and nondecreasing signing lifetime without querying installed apps")
    checks.add_argument("--check-renewal", action="store_true",
                        help="Check local profiles for later development signing candidates without installing")
    checks.add_argument("--check-installed", action="store_true",
                        help="Read WWP versions on paired devices. Exit 2 unless all match.")
    parser.add_argument("--require-extension", action="store_true",
                        help="Require a later effective signing expiry for every selected device")
    parser.add_argument("--upgrade-from", nargs=2, metavar=("VERSION", "BUILD"),
                        help="Compare signing team, app identity and keychain groups with archived IPAs")
    parser.add_argument("--model-baseline", nargs=3, action="append", default=[],
                        metavar=("MODEL", "VERSION", "BUILD"),
                        help="Override --upgrade-from for one selected model (repeatable)")
    parser.add_argument("--baseline-delivery", type=Path,
                        help="Trusted directory containing the --upgrade-from IPAs, source and checksums")
    args = parser.parse_args(argv)
    if args.require_extension and not (args.check_archives or args.check_before_upgrade):
        parser.error("--require-extension requires --check-archives or --check-before-upgrade")
    if args.model_baseline and not args.upgrade_from:
        parser.error("--model-baseline requires --upgrade-from VERSION BUILD")
    if args.baseline_delivery and not args.upgrade_from:
        parser.error("--baseline-delivery requires --upgrade-from VERSION BUILD")
    if args.model_baseline and not (args.check_before_upgrade or args.check_archives):
        parser.error("--model-baseline requires --check-before-upgrade or --check-archives")
    if args.check_archives and not args.upgrade_from:
        parser.error("--check-archives requires --upgrade-from VERSION BUILD")
    if args.check_before_upgrade and not args.upgrade_from:
        parser.error("--check-before-upgrade requires --upgrade-from VERSION BUILD")
    require(platform.system() == "Darwin", "Requires macOS, Xcode and Apple signing tools")
    require(re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", args.version) and args.build.isdecimal()
            and args.min_hours >= 0, "Invalid version, build or minimum lifetime")
    packages = sorted(args.delivery.glob(f"WWP-iOS-{args.version}-{args.build}-*.ipa"))
    require(packages, "No matching packages")
    with tempfile.TemporaryDirectory(prefix="wwp-ios-check-") as folder:
        root = Path(folder)
        devices = select_devices(paired_devices(root), args.model)
        require(devices and args.expect in (None, len(devices)), "Unexpected paired device count")
        coverage = {}
        deadlines = {}
        identifiers = set()
        now = datetime.now(timezone.utc)
        for index, ipa in enumerate(packages):
            target = root / str(index)
            ids, identifier, expiry = check_package(ipa, target, args, None if args.check_renewal else now)
            if args.symbols:
                check_symbols(target / "Payload/WWP.app", args.symbols)
            if args.check_renewal:
                for device in ids.intersection(devices):
                    deadlines[device] = max(deadlines.get(device, now + timedelta(hours=args.min_hours)),
                                            expiry)
            identifiers.add(identifier)
            coverage[ipa.name] = ids, expiry
        require(len(identifiers) == 1, "Different application identifiers across packages")
        groups = baseline_groups(devices, args.upgrade_from, args.model_baseline) if args.upgrade_from else {}
        archived = {}
        baseline = {}
        for group_index, (version, build) in enumerate(groups):
            require(re.fullmatch(r"[0-9]+(?:[.][0-9]+)*", version) and build.isdecimal()
                    and int(build) < int(args.build), "Invalid previous version or build")
            previous = argparse.Namespace(**vars(args))
            previous.version, previous.build = version, build
            previous.delivery = args.baseline_delivery or args.delivery
            archives = sorted(previous.delivery.glob(f"WWP-iOS-{version}-{build}-*.ipa"))
            require(archives, "No archived packages for previous build")
            covered = set()
            for index, ipa in enumerate(archives):
                ids, identity, expiry = check_package(ipa, root / f"previous-{group_index}-{index}", previous, None)
                require(identity in identifiers, "Upgrade signing identity or keychain groups changed")
                covered.update(ids)
                if args.check_before_upgrade or args.check_archives:
                    for device in ids.intersection(groups[version, build]):
                        baseline[device] = max(expiry, baseline.get(device, expiry))
            archived[version, build] = covered
            print(f"PASS signing identity and keychain groups match build {build}")
        report_packages(devices, coverage, baseline, require_extension=args.require_extension)
        print(f"PASS {len(packages)} packages cover {len(devices)} paired devices")
        if args.check_renewal:
            check_renewal(devices, next(iter(identifiers)), deadlines)
        if args.check_before_upgrade or args.check_archives:
            check_baselines(groups, archived, archives_only=args.check_archives)
        if args.check_installed:
            check_installed(devices, args.version, args.build)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, subprocess.TimeoutExpired, plistlib.InvalidFileException) as error:
        sys.exit(f"Preflight failed: {error}")
