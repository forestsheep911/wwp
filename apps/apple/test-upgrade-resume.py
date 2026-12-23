"""Exercise a WWP overlay upgrade on a booted iOS test simulator only."""
import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

BUNDLE = "com.boccaro.wwp"


def build(path):
    with (path / "Info.plist").open("rb") as stream:
        info = plistlib.load(stream)
    if info["CFBundleIdentifier"] != BUNDLE or info["DTPlatformName"] != "iphonesimulator":
        raise ValueError("Expected a WWP simulator app")
    return int(info["CFBundleVersion"])


def verified_build(path):
    version = build(path)
    subprocess.run(["codesign", "--verify", "--strict", "--deep", "--verbose=2", str(path)],
                   check=True, timeout=30)
    return version


def bundle_manifest(app):
    """Pin the simulator build before the UI runner can rebuild its target."""
    result = {}
    for path in app.rglob("*"):
        name = path.relative_to(app).as_posix()
        if path.is_symlink():
            result[name] = ("link", os.readlink(path))
        elif path.is_file():
            digest = hashlib.sha256()
            with path.open("rb") as stream:
                for block in iter(lambda: stream.read(1024 * 1024), b""):
                    digest.update(block)
            result[name] = ("file", digest.digest())
    return result


def check_bundle(app, expected):
    actual = bundle_manifest(app)
    if actual != expected:
        changes = sorted(name for name in actual.keys() | expected.keys()
                         if actual.get(name) != expected.get(name))
        raise RuntimeError(f"Simulator bundle differs in {len(changes)} file(s): {changes[:4]}")


def build_current(root, udid, output):
    # The UI test runner rebuilds WWP in its default products directory.
    # Keep the app under test outside that directory for the entire upgrade.
    derived = (root / ".local-data/apple/build").resolve()
    output = output.resolve()
    if output.is_relative_to(derived):
        raise ValueError("Choose a products directory outside the shared Xcode build cache")
    output.mkdir(parents=True, exist_ok=False)
    subprocess.run(["xcodebuild", "-project", "apps/apple/WWP.xcodeproj", "-scheme", "WWP",
                    "-configuration", "Debug", "-derivedDataPath", str(derived),
                    "-destination", "platform=iOS Simulator,id=" + udid,
                    "COMPILER_INDEX_STORE_ENABLE=NO", "CONFIGURATION_BUILD_DIR=" + str(output), "build"],
                   cwd=root, check=True, timeout=600)
    return output / "WWP.app"


def simctl(*args, timeout=6):
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


def fixture_positions(udid):
    """Only inspect synthetic long-video progress. Never log account keys or cookies."""
    data = Path(simctl("get_app_container", udid, BUNDLE, "data"))
    prefs = data / "Library" / "Preferences" / (BUNDLE + ".plist")
    if not prefs.exists():
        return {}
    positions = {}
    for key, value in plistlib.loads(prefs.read_bytes()).items():
        if not key.startswith("wwp.recent.") or key.count(".") != 2 or not isinstance(value, bytes):
            continue
        try:
            rows = json.loads(value)
        except (ValueError, UnicodeError):
            continue
        if isinstance(rows, list):
            for row in rows:
                if isinstance(row, dict) and row.get("id") == "demo/episode" and row.get("duration", 0) > 3600:
                    positions[key] = row.get("seconds")
    return positions


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("udid")
    parser.add_argument("--restart", action="store_true",
                        help="Restart the dedicated iOS simulator before testing keyboard shortcuts")
    parser.add_argument("previous", type=Path)
    parser.add_argument("current", type=Path, nargs="?")
    parser.add_argument("--build-current", type=Path, metavar="NEW_PRODUCTS_DIR",
                        help="Build the current simulator app from source into a new directory instead of supplying current")
    parser.add_argument("--restore-unavailable", action="store_true",
                        help="Return a temporary 503 on the first post-upgrade session check")
    parser.add_argument("--parent-lock", action="store_true",
                        help="Verify BL history stays hidden until PIN setup or unlock")
    parser.add_argument("--parent-cooldown", action="store_true",
                        help="Start a PIN cooldown before upgrading and verify the remaining wait")
    parser.add_argument("--settings-relaunch", action="store_true",
                        help="Exercise settings and two relaunches of one simulator build")
    parser.add_argument("--background-before-upgrade", action="store_true",
                        help="Send the old build to the Home Screen before termination")
    parser.add_argument("--background-seconds", type=int, choices=range(1, 11),
                        help="Allow the previous build time to flush preferences after Home")
    parser.add_argument("--jump-after-upgrade", action="store_true",
                        help="Jump forward with Command-Right and tap Pause before saving on the new build")
    parser.add_argument("--hidden-jump-after-upgrade", action="store_true",
                        help="After auto-hide, jump with Command-Right, double-tap to pause and reveal controls with a tap")
    parser.add_argument("--hidden-swipe-after-upgrade", action="store_true",
                        help="After Command-Right and double-tap pause with controls hidden, check the migrated swipe limit")
    parser.add_argument("--touch-swipe-after-upgrade", action="store_true",
                        help="Verify the migrated limit using only touch, without a hardware keyboard")
    parser.add_argument("--settings-during-playback", action="store_true",
                        help="Set the previous build's 20-minute limit during playback instead of before login")
    parser.add_argument("--login-upgrade", choices=("email", "passcode"),
                        help="Upgrade a saved cloud login to an email-only build")
    parser.add_argument("--terminate-after-login", action="store_true",
                        help="Terminate the old login fixture immediately after its first catalog appears")
    args = parser.parse_args()
    if args.terminate_after_login and not args.login_upgrade:
        parser.error("--terminate-after-login requires --login-upgrade")
    if args.login_upgrade and any(value for key, value in vars(args).items()
                                  if key not in {"login_upgrade", "udid", "previous", "current", "restart", "build_current", "terminate_after_login"}):
        parser.error("--login-upgrade does not use playback or PIN options")
    if args.touch_swipe_after_upgrade:
        if args.jump_after_upgrade or args.hidden_jump_after_upgrade or args.hidden_swipe_after_upgrade:
            parser.error("Use either the touch-only or keyboard upgrade flow")
        args.hidden_swipe_after_upgrade = True
    if args.hidden_swipe_after_upgrade:
        args.hidden_jump_after_upgrade = True
    if args.restore_unavailable and args.settings_relaunch:
        parser.error("--restore-unavailable requires an upgrade")
    if args.background_seconds and not args.background_before_upgrade:
        parser.error("--background-seconds requires --background-before-upgrade")
    if sys.platform != "darwin":
        parser.error("Requires macOS and Xcode")
    devices = json.loads(simctl("list", "devices", "booted", "-j"))["devices"]
    if not any(d["udid"] == args.udid for runtime, group in devices.items()
               if ".iOS-" in runtime for d in group if d["state"] == "Booted"):
        parser.error("Select a booted iOS simulator by UDID")
    if args.build_current and (args.current or args.settings_relaunch):
        parser.error("--build-current replaces current and requires an upgrade")
    if args.settings_relaunch == bool(args.current or args.build_current):
        parser.error("Use one build for --settings-relaunch, two builds for upgrade")
    root = Path(__file__).resolve().parents[2]
    apps = [args.previous.resolve()]
    try:
        versions = [verified_build(apps[0])]
        if args.build_current:
            args.current = build_current(root, args.udid, args.build_current)
        if args.current:
            apps.append(args.current.resolve())
            versions.append(verified_build(apps[-1]))
        manifests = [bundle_manifest(path) for path in apps]
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        parser.error(str(error))
    if args.restore_unavailable and args.parent_lock and (versions[0] < 350 or versions[-1] < 457):
        parser.error("PIN restore outage requires an existing PIN and email-only target")
    if args.parent_cooldown and (not args.parent_lock or versions[0] < 350 or versions[-1] < 362):
        parser.error("--parent-cooldown requires --parent-lock, previous build 350+ and current build 362+")
    if args.parent_lock and (args.settings_relaunch or args.jump_after_upgrade or args.hidden_jump_after_upgrade
                             or args.background_before_upgrade or args.settings_during_playback
                             or not (versions[0] < 338 <= versions[-1] or versions[0] >= 350)):
        parser.error("--parent-lock requires a pre-PIN to PIN upgrade or two builds from 350 onward without playback options")
    if args.settings_relaunch and (versions[0] < 301 or args.hidden_jump_after_upgrade or args.jump_after_upgrade or args.background_before_upgrade or args.settings_during_playback):
        parser.error("--settings-relaunch requires build 301+ without upgrade options")
    if args.settings_during_playback and (versions[0] < 301 or not args.hidden_swipe_after_upgrade):
        parser.error("--settings-during-playback requires build 301+ and --hidden-swipe-after-upgrade")
    if not args.settings_relaunch and versions[0] >= versions[1]:
        parser.error("Expected increasing build numbers")
    if args.restart:
        print("Restarting dedicated iOS simulator before upgrade tests", flush=True)
        try:
            simctl("shutdown", args.udid, timeout=60)
        finally:
            simctl("bootstatus", args.udid, "-b", timeout=180)
    test = "testSettingsResume" if args.settings_relaunch else "testUpgradeResume"
    if args.parent_lock:
        test = "testParentUpgrade"
    if args.login_upgrade:
        test = "testEmailUpgrade" if args.login_upgrade == "email" else "testPasscodeUpgrade"
    command = ["node", "--import", "tsx", "apps/apple/test-online.mjs",
               "-destination", "platform=iOS Simulator,id=" + args.udid,
               "-only-testing:WWPUITests/OnlineTests/" + test]
    # XCUIApplication.launch() can reinstall the Xcode target over our old build.
    # Recent PIN baselines can exercise the production login screen on both sides.
    parent_email = args.parent_lock and versions[0] >= 511
    resume_email = test == "testUpgradeResume" and versions[0] >= 511
    def launch(port):
        # Use the shipping email-only restore policy on the upgraded build.
        email_only = args.login_upgrade or versions[-1] >= 457
        flags = ["-emailOnlyFixture"] if resume_email or parent_email or (email_only and len(installed) == 2) else []
        subprocess.run(["xcrun", "simctl", "launch", args.udid, BUNDLE, *flags], check=True,
                       env=dict(os.environ, SIMCTL_CHILD_WWP_FIXTURE_PORT=port), timeout=10)

    installed = []
    baseline = {}

    def report(stage):
        if args.login_upgrade:
            data = Path(simctl("get_app_container", args.udid, BUNDLE, "data"))
            prefs = data / "Library" / "Preferences" / (BUNDLE + ".plist")
            marker = plistlib.loads(prefs.read_bytes()).get("fixture.login." + port) if prefs.is_file() else None
            state = "missing" if marker is None else "cloud" if marker == "云端站" else "other"
            print("Fixture login marker", stage, state, flush=True)
            return
        values = fixture_positions(args.udid)
        changed = [round(v, 3) for k, v in values.items() if k not in baseline and isinstance(v, (float, int))]
        print("Fixture preferences seconds", stage, changed, flush=True)
        data = Path(simctl("get_app_container", args.udid, BUNDLE, "data"))
        directory = data / "Library" / "Application Support" / "PlaybackProgress"
        for key in values.keys() - baseline.keys():
            path = directory / (key.replace("/", "_") + ".json")
            if path.is_file():
                entries = json.loads(base64.b64decode(json.loads(path.read_bytes())["entries"]))
                print("Atomic file seconds", stage, [r["seconds"] for r in entries if r["id"] == "demo/episode"], flush=True)

    with subprocess.Popen(command, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, env=dict(os.environ, TEST_RUNNER_WWP_UPGRADE_RESUME="1",
                                              TEST_RUNNER_WWP_TERMINATE_AFTER_LOGIN="1" if args.terminate_after_login else "0",
                                              TEST_RUNNER_WWP_SETTINGS_BEFORE_UPGRADE="1" if args.settings_during_playback else "0",
                                              TEST_RUNNER_WWP_UPGRADE_503="1" if args.restore_unavailable else "0",
                                              TEST_RUNNER_WWP_UPGRADE_BACKGROUND="1" if args.background_before_upgrade else "0",
                                              TEST_RUNNER_WWP_BACKGROUND_SECONDS=str(args.background_seconds or 0),
                                              TEST_RUNNER_WWP_UPGRADE_JUMP="1" if args.jump_after_upgrade or args.hidden_jump_after_upgrade else "0",
                                              TEST_RUNNER_WWP_REPLAY_REWIND="1" if args.touch_swipe_after_upgrade and versions[-1] >= 301 else "0",
                                              TEST_RUNNER_WWP_UPGRADE_TOUCH="1" if args.touch_swipe_after_upgrade else "0",
                                              TEST_RUNNER_WWP_UPGRADE_SWIPE="1" if args.hidden_swipe_after_upgrade else "0",
                                              TEST_RUNNER_WWP_UPGRADE_HIDDEN="1" if args.hidden_jump_after_upgrade else "0",
                                              TEST_RUNNER_WWP_RESUME_EMAIL="1" if resume_email else "0",
                                              TEST_RUNNER_WWP_PARENT_EMAIL="1" if parent_email else "0",
                                              TEST_RUNNER_WWP_PARENT_COOLDOWN="1" if args.parent_cooldown else "0",
                                              TEST_RUNNER_WWP_BEFORE_BUILD=str(versions[0]),
                                              TEST_RUNNER_WWP_AFTER_BUILD=str(versions[-1]))) as run:
        for line in run.stdout:
            print(line, end="", flush=True)
            if line.startswith("Saved before upgrade "):
                report("at save marker")
            match = re.fullmatch(r"WWP (install previous|install current|relaunch) simulator build (\d+)", line.strip())
            if not match:
                continue
            stage, port = match.groups()
            if stage == "relaunch":
                report("before relaunch")
                launch(port)
            else:
                index = 0 if stage == "install previous" else 1
                if len(installed) != index or verified_build(apps[index]) != versions[index]:
                    raise RuntimeError("Unexpected upgrade stage or changed build")
                if index == 1:
                    report("after termination")
                check_bundle(apps[index], manifests[index])
                simctl("install", args.udid, str(apps[index]))
                path = Path(simctl("get_app_container", args.udid, BUNDLE, "app"))
                check_bundle(path, manifests[index])
                installed.append(verified_build(path))
                print("Verified installed bundle files", len(manifests[index]), flush=True)
                print("Simulator installed build", installed[-1], flush=True)
                if installed[-1] != versions[index]:
                    raise RuntimeError("Installed version mismatch")
                if index == 0:
                    baseline = fixture_positions(args.udid)
                else:
                    report("after overlay before launch")
                launch(port)
        return run.wait() or int(installed != versions)


if __name__ == "__main__":
    sys.exit(main())
