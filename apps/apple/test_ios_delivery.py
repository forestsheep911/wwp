"""Device reporting tests. No connected devices or Xcode required."""
import contextlib
from datetime import datetime, timedelta, timezone
import hashlib
import io
import json
import plistlib
import runpy
import subprocess
import tempfile
import zipfile
import unittest
from pathlib import Path
from unittest.mock import patch


delivery = runpy.run_path(str(Path(__file__).with_name("verify-ios-delivery.py")))
bundle = delivery["BUNDLE"]


def report(version="0.99.13", build="113", identity=bundle, missing=False):
    apps = [] if missing else [dict(version=version, bundleVersion=build, bundleIdentifier=identity)]
    payload = dict(result=dict(matchingBundleIdentifier=bundle, apps=apps))
    return subprocess.CompletedProcess([], 0, stdout=json.dumps(payload).encode())


class RenewalCheck(unittest.TestCase):
    def test_displayed_deadline_tracks_renewal(self):
        check = delivery["check_displayed_expiry"]
        now = datetime.now(timezone.utc)
        check({"CFBundleVersion": "581"}, now)
        info = {"CFBundleVersion": "582"}
        with self.assertRaisesRegex(ValueError, "expiry label"):
            check(info, now)
        info["WWPSigningExpiry"] = int(now.timestamp())
        check(info, now)
        with self.assertRaisesRegex(ValueError, "expiry label"):
            check(info, now + timedelta(hours=1))
        info["WWPSigningExpiry"] = str(int(now.timestamp()))
        with self.assertRaisesRegex(ValueError, "expiry label"):
            check(info, now)

    def test_scan_skips_invalid_local_profiles_without_exposing_names(self):
        scan = delivery["local_profiles"]
        valid = dict(DeveloperCertificates=[b"cert"], ProvisionedDevices=["phone"],
                     ExpirationDate=datetime(2026, 12, 31))
        def decode(*args):
            if args[-1].stem == "private-name":
                raise ValueError("private-name")
            return {"broken": b"not a plist", "list": plistlib.dumps([]),
                    "truncated": b'<?xml version="1.0"?><plist>',
                    "shape": plistlib.dumps(dict(valid, ProvisionedDevices="phone")),
                    "good": plistlib.dumps(valid)}[args[-1].stem]

        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp) / "Library/MobileDevice/Provisioning Profiles"
            folder.mkdir(parents=True)
            for name in ("private-name", "broken", "list", "shape", "truncated", "good"):
                (folder / (name + ".mobileprovision")).touch()
            warnings = io.StringIO()
            with patch.object(Path, "home", return_value=Path(tmp)), patch.dict(scan.__globals__, run=decode), \
                    contextlib.redirect_stderr(warnings):
                self.assertEqual(list(scan()), [(folder / "good.mobileprovision", valid)])
            self.assertIn("Skipped 5", warnings.getvalue())
            self.assertNotIn("private-name", warnings.getvalue())

    def test_plan_requires_complete_coverage_and_selects_longest_per_device(self):
        renewal = runpy.run_path(str(Path(__file__).with_name("renew-ios.py")))
        devices = {"a": ("phone", None), "b": ("air", None)}
        start = datetime(2026, 12, 25, tzinfo=timezone.utc)
        later = start + timedelta(days=2)
        latest = start + timedelta(days=4)
        def candidate(expiry, ids):
            return {"ProvisionedDevices": ids, "signer": (expiry, "fixture")}
        def plan(*profiles):
            return renewal["plan"](devices, None, {"a": start, "b": start}, profiles, set())
        with patch.object(renewal["verify"], "profile_signer", side_effect=lambda p, *_: p.get("signer")):
            both = ("first", candidate(later, ["a", "b", "excluded"]))
            best = ("second", candidate(latest, ["a"]))
            self.assertEqual(plan(best, both), {(latest, "second", "fixture"): {"a"},
                                                 (later, "first", "fixture"): {"b"}})
            self.assertEqual(plan(both), {(later, "first", "fixture"): {"a", "b"}})
            with self.assertRaisesRegex(ValueError, "air"):
                plan(best, ("same", candidate(start, ["b"])), ("invalid", {}))

    def test_embedded_platform_and_keychain_permissions(self):
        permits = delivery["permits_development_identity"]
        app = "TEAM." + bundle
        signed = {"application-identifier": app, "com.apple.developer.team-identifier": "TEAM"}
        identity = delivery["signing_identity"](signed)
        def profile(groups, platforms=("iOS", "xrOS")):
            return {"Platform": list(platforms),
                    "Entitlements": {**signed, "get-task-allow": True, "keychain-access-groups": groups}}
        self.assertTrue(permits(profile([app]), identity))
        self.assertTrue(permits(profile(["TEAM.*"]), identity))
        self.assertFalse(permits(profile(["TEAM.*"], ["OSX"]), identity))
        for groups in (None, "TEAM.*", [], [None], ["TEAM2.*"], ["TEAM.other"]):
            with self.subTest(groups=groups):
                self.assertFalse(permits(profile(groups), identity))
        shared = delivery["signing_identity"]({**signed, "keychain-access-groups": [app, "TEAM.shared"]})
        self.assertFalse(permits(profile([app]), shared))
        self.assertTrue(permits(profile([app, "TEAM.shared"]), shared))

    @patch("subprocess.run")
    def test_certificate_expiry(self, run):
        read = delivery["signer_expiry"]
        run.return_value = subprocess.CompletedProcess([], 0, stdout=b"notAfter=Dec  4 13:40:29 2026 GMT\n")
        self.assertEqual(read(b"fixture"), datetime(2026, 12, 4, 13, 40, 29, tzinfo=timezone.utc))
        for code, output in [(1, b""), (0, b"notAfter=invalid"), (0, b"")]:
            run.return_value = subprocess.CompletedProcess([], code, stdout=output)
            with self.assertRaises(ValueError):
                read(b"fixture")

    def test_candidate_requires_later_expiry_per_selected_device(self):
        check = delivery["renewal_candidates"]
        expiry = datetime(2026, 12, 25, tzinfo=timezone.utc)
        deadlines = {"phone": expiry - timedelta(seconds=1), "air": expiry,
                     "other": expiry + timedelta(hours=1)}
        cert = b"fixture"
        signers = {hashlib.sha1(cert, usedforsecurity=False).hexdigest().upper()}
        identity = ("TEAM.app", "TEAM", ("TEAM.app", "TEAM.shared"))
        entitlements = {"application-identifier": "TEAM.app", "com.apple.developer.team-identifier": "TEAM",
                        "get-task-allow": True, "keychain-access-groups": ["TEAM.*"]}
        profile = {"Platform": ["iOS"], "ExpirationDate": expiry.replace(tzinfo=None), "Entitlements": entitlements,
                   "DeveloperCertificates": [cert], "ProvisionedDevices": [*deadlines, "excluded"]}
        with patch.dict(check.__globals__, signer_expiry=lambda _: expiry + timedelta(days=1)):
            self.assertEqual(check(profile, identity, signers, deadlines), {"phone": expiry})
        with patch.dict(check.__globals__, signer_expiry=lambda _: deadlines["phone"]):
            self.assertFalse(check(profile, identity, signers, deadlines))
        with patch.dict(check.__globals__, signer_expiry=lambda _: expiry - timedelta(days=1)):
            self.assertEqual(check(profile, identity, signers, {"phone": expiry - timedelta(days=2)}),
                             {"phone": expiry - timedelta(days=1)})
        self.assertFalse(check(profile, identity, set(), deadlines))
        for field, value in (("application-identifier", "TEAM.other"),
                             ("com.apple.developer.team-identifier", "OTHER"),
                             ("get-task-allow", False), ("keychain-access-groups", ["TEAM.app"]),
                             ("keychain-access-groups", ["TEAM2.*"])):
            with self.subTest(field=field, value=value):
                candidate = dict(profile, Entitlements={**entitlements, field: value})
                self.assertFalse(check(candidate, identity, signers, deadlines))


class DeviceCheck(unittest.TestCase):
    def test_snapshot_selects_best_before_signing(self):
        select = runpy.run_path(str(Path(__file__).with_name("sign-snapshot-ios.py")))["select_profiles"]
        devices = {"a": ("phone", None), "b": ("tablet", None)}
        minimum = datetime(2026, 1, 1, tzinfo=timezone.utc)
        shared = (minimum + timedelta(days=1), "first", "local")
        later = (minimum + timedelta(days=2), "second", "local")
        unavailable = (later[0], "third", "missing")
        both = ({"a", "b", "other"}, shared)
        def plan(*profiles):
            return select(devices, profiles, {"local"}, minimum)
        self.assertEqual(plan(both, ({"a"}, later)), [(shared, {"b"}), (later, {"a"})])
        self.assertEqual(plan(({"a"}, later), both), [(later, {"a"}), (shared, {"b"})])
        self.assertEqual(plan(({"a"}, unavailable), both, ({"a"}, later)), [(shared, {"b"}), (later, {"a"})])
        with self.assertRaisesRegex(ValueError, "identity.*phone"):
            plan(both, ({"a"}, unavailable))
        with self.assertRaisesRegex(ValueError, "coverage.*tablet"):
            plan(({"a"}, later))
        with self.assertRaisesRegex(ValueError, "lifetime.*phone"):
            plan(({"a", "b"}, (minimum, "old", "local")))

    def test_profile_selection_by_device(self):
        report = delivery["report_packages"]
        start = datetime(2026, 1, 1, tzinfo=timezone.utc)
        later = start + timedelta(days=2)
        devices = {"a": ("phone", "connected"), "b": ("tablet", "offline")}
        coverage = {"shared.ipa": ({"a", "b"}, start), "phone.ipa": ({"a"}, later)}
        with contextlib.redirect_stdout(io.StringIO()) as out:
            report(devices, coverage, {"a": start, "b": start})
            lines = out.getvalue().splitlines()
            self.assertIn("phone.ipa", lines[0])
            self.assertNotIn("shared.ipa", lines[0])
            self.assertIn("extended from", lines[0])
            self.assertIn("unchanged", lines[1])
            with self.assertRaisesRegex(ValueError, "tablet upgrade shortens"):
                report(devices, coverage, {"b": later})

            with self.assertRaisesRegex(ValueError, "tablet renewal must extend"):
                report(devices, coverage, {"a": start, "b": start}, require_extension=True)
            with self.assertRaisesRegex(ValueError, "Missing renewal baseline for tablet"):
                report(devices, coverage, {"a": start}, require_extension=True)
            report(devices, coverage, {"a": start, "b": start - timedelta(days=1)}, require_extension=True)

    def test_upgrade_lifetime_before_live_query(self):
        main = delivery["main"]
        start = datetime(2026, 1, 1, tzinfo=timezone.utc)
        later = start + timedelta(days=1)
        with tempfile.TemporaryDirectory() as tmp, patch("platform.system", return_value="Darwin"):
            for suffix in ("10-short", "10-long", "11-tablet", "12-target"):
                (Path(tmp) / f"WWP-iOS-1.0-{suffix}.ipa").touch()
            def package(path, *_):
                return {"a", "b"}, "identity", later if "long" in path.name else start
            mocks = dict(paired_devices=lambda root: {"a": ("phone", "connected"), "b": ("tablet", "connected")},
                         check_package=package, installed_version=lambda *args: self.fail("Unexpected device query"))
            with patch.dict(main.__globals__, **mocks), contextlib.redirect_stdout(io.StringIO()):
                for flag in ("--check-before-upgrade", "--check-archives"):
                    with self.assertRaisesRegex(ValueError, "phone upgrade shortens"):
                        main(["1.0", "12", "--delivery", tmp, "--upgrade-from", "1.0", "10",
                              "--model-baseline", "tablet", "1.0", "11", flag])

    def test_mixed_upgrade(self):
        devices = {"a": ("phone", "connected"), "b": ("mini", "connected")}
        old, newer = ("1.0", "10"), ("1.1", "11")
        groups = delivery["baseline_groups"](devices, old, [("mini", *newer)])
        check = delivery["check_baselines"]
        seen = {}
        def read(device, state, version, build):
            seen[device] = (version, build)
            return ("offline" if device == "a" else "matched", "")
        with patch.dict(check.__globals__, installed_version=read), contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaisesRegex(ValueError, "No archived profile for mini"):
                check(groups, {old: {"a", "b"}, newer: {"a"}})
            self.assertFalse(seen)
            with self.assertRaises(SystemExit) as error:
                check(groups, {old: {"a"}, newer: {"b"}})
            self.assertEqual(error.exception.code, 2)
            self.assertEqual(seen, {"a": old, "b": newer})

    def test_archive_only_mixed_upgrade(self):
        main = delivery["main"]
        with tempfile.TemporaryDirectory() as tmp, patch("platform.system", return_value="Darwin"):
            coverage = {"12": {"a", "b"}, "10": {"a"}, "11": {"b"}}
            for build in coverage:
                (Path(tmp) / f"WWP-iOS-1.0-{build}-test.ipa").touch()
            argv = ["1.0", "12", "--delivery", tmp, "--upgrade-from", "1.0", "10",
                    "--model-baseline", "mini", "1.0", "11", "--check-archives"]
            mocks = dict(paired_devices=lambda root: {"a": ("phone", "unavailable"), "b": ("mini", "connected")},
                         check_package=lambda ipa, root, args, now: (coverage[args.build], "identity", now or datetime(2025, 1, 1, tzinfo=timezone.utc)),
                         installed_version=lambda *args: self.fail("Unexpected live app query"))
            with patch.dict(main.__globals__, **mocks), contextlib.redirect_stdout(io.StringIO()) as out:
                main(argv)
                self.assertIn("mini  archived baseline 1.0 (11)", out.getvalue())
                self.assertIn("installed versions not checked", out.getvalue())
                coverage["11"] = {"a"}
                with self.assertRaisesRegex(ValueError, "No archived profile for mini"):
                    main(argv)
            for bad in (argv + ["--check-before-upgrade"], ["1.0", "12", "--check-archives"]):
                with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as error:
                    main(bad)
                self.assertEqual(error.exception.code, 2)

    def test_ambiguous_baseline(self):
        group = delivery["baseline_groups"]
        devices = {"a": ("phone", "connected"), "b": ("mini", "connected")}
        entry = ("mini", "1.1", "11")
        for overrides in ([entry, entry], [("unknown", "1.1", "11")], [entry, ("phone", "1.1", "11")]):
            with self.assertRaises(ValueError):
                group(devices, ("1.0", "10"), overrides)
        with self.assertRaises(ValueError):
            group(dict(devices, c=devices["b"]), ("1.0", "10"), [entry])


    def test_target_selection(self):
        select = delivery["select_devices"]
        paired = {"a": ("phone", "connected"), "b": ("air", "unavailable"), "c": ("other", "connected")}
        self.assertEqual(select(paired, None), paired)
        self.assertEqual(select(paired, ["air", "phone"]), {"a": paired["a"], "b": paired["b"]})
        for models in (["air", "air"], ["unknown"], ["phone", "unknown"]):
            with self.assertRaises(ValueError):
                select(paired, models)
        with self.assertRaises(ValueError):
            select({**paired, "d": paired["a"]}, ["phone"])

    def test_separate_upgrade_baseline(self):
        main = delivery["main"]
        with tempfile.TemporaryDirectory() as temp, contextlib.redirect_stdout(io.StringIO()):
            current = Path(temp) / "new"
            old = Path(temp) / "old"
            current.mkdir()
            old.mkdir()
            target = current / "WWP-iOS-2.0-2-new.ipa"
            previous = old / "WWP-iOS-1.0-1-old.ipa"
            target.touch()
            # A second old archive in --delivery must not mask a missing explicit baseline.
            (current / previous.name).touch()
            seen = []
            def package(path, root, args, now):
                self.assertEqual(path.parent, args.delivery)
                self.assertTrue(args.require_source)
                seen.append(path)
                return {"a"}, "identity", now or datetime(2025, 1, 1, tzinfo=timezone.utc)
            argv = ["2.0", "2", "--delivery", str(current), "--require-source",
                    "--upgrade-from", "1.0", "1", "--check-before-upgrade"]
            mocks = dict(paired_devices=lambda root: {"a": ("phone", "connected")},
                         check_package=package, installed_version=lambda *args: ("matched", ""))
            with patch("platform.system", return_value="Darwin"), patch.dict(main.__globals__, **mocks):
                main(argv)
                self.assertEqual(seen, [target, current / previous.name])
                argv.extend(["--baseline-delivery", str(old)])
                with self.assertRaisesRegex(ValueError, "No archived packages"):
                    main(argv)
                previous.touch()
                main(argv)
                self.assertEqual(seen[-2:], [target, previous])
                def mismatched(path, *args):
                    return {"a"}, path.parent, None
                with patch.dict(main.__globals__, check_package=mismatched):
                    with self.assertRaisesRegex(ValueError, "identity or keychain"):
                        main(argv)

    def test_baseline_directory_requires_upgrade_version(self):
        for script in ("verify-ios-delivery.py", "renew-ios.py"):
            argv = ["1.0", "1", "--baseline-delivery", "old"]
            if script == "renew-ios.py":
                argv.extend(["--model", "phone", "--rehearse"])
            with self.subTest(script=script), contextlib.redirect_stderr(io.StringIO()) as err:
                with patch("sys.argv", [script, *argv]), self.assertRaises(SystemExit) as stopped:
                    runpy.run_path(str(Path(__file__).with_name(script)))["main"]()
                self.assertEqual(stopped.exception.code, 2)
                self.assertIn("--baseline-delivery requires --upgrade-from", err.getvalue())

    def test_archived_renewal_requires_upgrade_rehearsal(self):
        script = "renew-ios.py"
        for mode in (["--output", "release", "--upgrade-from", "0.9", "350"],
                     ["--rehearse"], ["--rehearse", "--check-installed"]):
            argv = [script, "1.0", "421", "--model", "phone", "--check-archives", *mode]
            with self.subTest(mode=mode), contextlib.redirect_stderr(io.StringIO()) as err:
                with patch("sys.argv", argv), self.assertRaises(SystemExit) as stopped:
                    runpy.run_path(str(Path(__file__).with_name(script)))["main"]()
                self.assertEqual(stopped.exception.code, 2)
                self.assertIn("--check-archives requires --rehearse and --upgrade-from", err.getvalue())

    def test_renewal_cannot_require_two_installed_versions(self):
        script = "renew-ios.py"
        argv = [script, "1.0", "421", "--model", "phone", "--rehearse",
                "--check-installed", "--upgrade-from", "0.9", "350"]
        with contextlib.redirect_stderr(io.StringIO()) as err:
            with patch("sys.argv", argv), self.assertRaises(SystemExit) as stopped:
                runpy.run_path(str(Path(__file__).with_name(script)))["main"]()
        self.assertEqual(stopped.exception.code, 2)
        self.assertIn("--check-installed", err.getvalue().splitlines()[-1])
        self.assertIn("--upgrade-from", err.getvalue().splitlines()[-1])

    def test_upgrade_baseline(self):
        def check(devices, covered, version, build):
            key = version, build
            delivery["check_baselines"]({key: devices}, {key: covered})
        targets = {"a": ("phone", "connected"), "b": ("air", "connected")}
        with patch.dict(delivery["check_baselines"].__globals__, installed_version=lambda uid, state, version, build:
                        ("matched" if version == "1.0" and build == "187" else "different", "")):
            with self.assertRaisesRegex(ValueError, "No archived profile for air"):
                check(targets, {"a"}, "1.0", "187")
            with contextlib.redirect_stdout(io.StringIO()):
                check(targets, {"a", "b", "extra"}, "1.0", "187")
                with self.assertRaises(SystemExit) as error:
                    check(targets, {"a", "b"}, "1.0", "186")
                self.assertEqual(error.exception.code, 2)

    def test_upgrade_identity(self):
        identity = delivery["signing_identity"]
        app = "team." + bundle
        signed = {"application-identifier": app, "com.apple.developer.team-identifier": "team"}
        baseline = identity(signed)
        self.assertEqual(baseline, identity({**signed, "keychain-access-groups": [app]}))
        for change in ({"application-identifier": "other." + bundle},
                       {"com.apple.developer.team-identifier": "other"},
                       {"keychain-access-groups": ["other", app]}):
            self.assertNotEqual(baseline, identity({**signed, **change}))
        for groups in ([], "", [None]):
            with self.assertRaises(ValueError):
                identity({**signed, "keychain-access-groups": groups})


    @patch("subprocess.run")
    def test_tunnel_timeout_recovery(self, run):
        timeout = subprocess.CompletedProcess([], 1, stdout=b'{"error":"secret timed out"}')
        run.side_effect = [timeout, report(), subprocess.TimeoutExpired("query", 15), report(build="112")]
        check = delivery["installed_version"]
        self.assertEqual(check("secret", "connecting", "0.99.13", "113"), ("matched", "0.99.13 (113)"))
        self.assertEqual(check("secret", "connected", "0.99.13", "113"), ("different", "0.99.13 (112)"))
        self.assertEqual([call.args[0][-1] for call in run.call_args_list], ["10", "20", "10", "20"])

    @patch("subprocess.run")
    def test_timeout_limit_and_unrelated_failure(self, run):
        timeout = subprocess.CompletedProcess([], 1, stderr=b"secret TIMED OUT")
        run.side_effect = [timeout, timeout, subprocess.CompletedProcess([], 1, stderr=b"secret denied")]
        check = delivery["installed_version"]
        self.assertEqual(check("secret", "connecting", "1", "1"), ("unverified", "device query timed out twice"))
        self.assertEqual(check("secret", "connected", "1", "1"), ("unverified", "device query failed"))
        self.assertEqual(run.call_count, 3)

    @patch("subprocess.run")
    def test_locked_device_without_identifiers(self, run):
        for message in (b"device was still locked", b"has not been unlocked recently"):
            run.return_value = subprocess.CompletedProcess([], 1, stderr=b"secret " + message)
            with contextlib.redirect_stdout(io.StringIO()) as output, self.assertRaises(SystemExit) as error:
                delivery["check_installed"]({"secret": ("pad", "disconnected")}, "0.99.72", "172")
            self.assertEqual(error.exception.code, 2)
            self.assertIn("unverified  unlock device and retry", output.getvalue())
            self.assertNotIn("secret", output.getvalue())
        self.assertEqual(run.call_count, 2)

    @patch("subprocess.run")
    def test_matching_devices(self, run):
        run.return_value = report()
        devices = {"secret1": ("phone", "connected"), "secret2": ("pad", "disconnected")}
        with contextlib.redirect_stdout(io.StringIO()) as output:
            delivery["check_installed"](devices, "0.99.13", "113")
        self.assertIn("matched=2", output.getvalue())
        self.assertNotIn("secret", output.getvalue())
        self.assertEqual(run.call_count, 2)
        for call in run.call_args_list:
            command = call.args[0]
            self.assertEqual(command[:5], ["xcrun", "devicectl", "device", "info", "apps"])
            self.assertEqual(command[command.index("--bundle-id") + 1], bundle)

    @patch("subprocess.run")
    def test_incomplete_devices(self, run):
        run.side_effect = [
            report(build="112"), report(version="0.72"), report(missing=True),
            report(identity="other"), subprocess.TimeoutExpired("query", 15),
            subprocess.TimeoutExpired("query", 25),
            subprocess.CompletedProcess([], 1), subprocess.CompletedProcess([], 0, stdout=b"bad"),
            report()
        ]
        devices = {"secret0": ("phone", "unavailable")}
        devices.update({f"secret{i}": ("pad", "connected") for i in range(1, 9)})
        with contextlib.redirect_stdout(io.StringIO()) as output, self.assertRaises(SystemExit) as exit_code:
            delivery["check_installed"](devices, "0.99.13", "113")
        self.assertEqual(exit_code.exception.code, 2)
        self.assertEqual(run.call_count, 9)
        self.assertIn("matched=1 different=2 missing=1 offline=1 unverified=4", output.getvalue())
        self.assertNotIn("secret", output.getvalue())


class SourceTests(unittest.TestCase):
    def test_symbols_match_signed_image(self):
        check = delivery["check_symbols"]
        row = b"UUID: 12345678-1234-5678-1234-123456789abc (arm64) path with spaces"
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            symbols = root / "WWP.app.dSYM"
            dwarf = symbols / "Contents/Resources/DWARF/WWP"
            dwarf.parent.mkdir(parents=True)
            with self.assertRaisesRegex(ValueError, "Missing WWP"):
                check(root, symbols)
            dwarf.touch()
            with patch.dict(check.__globals__, run=lambda *args: row):
                check(root, symbols)
            for other in (b"", row.replace(b"abc", b"def"), row.replace(b"arm64", b"x86_64"), row + b"\n" + row):
                replies = iter([row, other])
                with patch.dict(check.__globals__, run=lambda *args: next(replies)):
                    with self.assertRaises(ValueError):
                        check(root, symbols)

    def test_unsigned_release_for_profile_reuse(self):
        validate = runpy.run_path(str(Path(__file__).with_name("sign-snapshot-ios.py")))["validate"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            app = root / "WWP.app"
            app.mkdir()
            archive = root / "source.zip"
            archive.write_bytes(b"snapshot")
            (app / "WWPSource.sha256").write_text(hashlib.sha256(archive.read_bytes()).hexdigest() + "\n", encoding="ascii")
            icons = {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon", "CFBundleIconFiles": ["icon"]}}
            info = {"CFBundleIdentifier": bundle, "CFBundleShortVersionString": "1.2", "CFBundleVersion": "5",
                    "CFBundleIcons": icons, "CFBundleIcons~ipad": icons}
            (app / "Info.plist").write_bytes(plistlib.dumps(info))
            validate(app, archive, "1.2", "5")
            for version, build in [("1.1", "5"), ("1.2", "6")]:
                with self.assertRaisesRegex(ValueError, "snapshot version"):
                    validate(app, archive, version, build)
            for name in ["embedded.mobileprovision", "_CodeSignature", "scene1.mp4"]:
                (app / name).touch()
                with self.assertRaises(ValueError):
                    validate(app, archive, "1.2", "5")
                (app / name).unlink()
            archive.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, "snapshot mismatch"):
                validate(app, archive, "1.2", "5")

    def test_snapshot_scratch_lifetime(self):
        build = runpy.run_path(str(Path(__file__).with_name("snapshot-ios.py")))["build_release"]
        for failure in (None, subprocess.CalledProcessError(1, "xcodebuild"), KeyboardInterrupt()):
            with self.subTest(failure=failure), tempfile.TemporaryDirectory() as tmp:
                work = Path(tmp)
                unrelated = work / ".xcode-existing"
                unrelated.mkdir()

                def compile_fixture(command, cwd, check):
                    self.assertIn("COMPILER_INDEX_STORE_ENABLE=NO", command)
                    self.assertTrue(check)
                    self.assertEqual(cwd, work)
                    scratch = Path(command[command.index("-derivedDataPath") + 1])
                    self.assertEqual(scratch.parent, work)
                    (scratch / "ModuleCache.noindex").mkdir()
                    (scratch / "Logs").mkdir()
                    (scratch / "Logs/result").write_text("build log")
                    product = scratch / "Build/Products/Release-iphoneos/WWP.app"
                    product.mkdir(parents=True)
                    product.with_suffix(".app.dSYM").mkdir()
                    if failure:
                        raise failure

                with patch.object(subprocess, "run", side_effect=compile_fixture):
                    if failure:
                        with self.assertRaises(type(failure)):
                            build(work)
                    else:
                        self.assertTrue(build(work).is_dir())
                self.assertEqual(list(work.glob(".xcode-*")), [unrelated])
                self.assertEqual((work / "build/Logs/result").read_text(), "build log")
                self.assertTrue((work / "build/Build/Products/Release-iphoneos/WWP.app.dSYM").is_dir())

    def test_snapshot_interrupted_write_and_concurrent_publish(self):
        freeze = runpy.run_path(str(Path(__file__).with_name("snapshot-ios.py")))["freeze"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            project = root / "WWP.xcodeproj"
            project.mkdir()
            (project / "project.pbxproj").write_bytes(b"project")
            archive = root / "source.zip"
            for failure in (OSError("disk full"), KeyboardInterrupt()):
                with patch.object(zipfile.ZipFile, "writestr", side_effect=failure):
                    with self.assertRaises(type(failure)):
                        freeze(root, archive)
                self.assertEqual(list(root.iterdir()), [project])
            with patch.object(zipfile.ZipFile, "testzip", return_value="corrupt.swift"):
                with self.assertRaisesRegex(ValueError, "corrupt.swift"):
                    freeze(root, archive)
            self.assertEqual(list(root.iterdir()), [project])
            self.assertEqual(freeze(root, archive), hashlib.sha256(archive.read_bytes()).hexdigest())
            other = root / "concurrent.zip"
            original = zipfile.ZipFile.writestr

            def publish_first(writer, *args, **kwargs):
                other.write_bytes(b"previously accepted")
                return original(writer, *args, **kwargs)

            with patch.object(zipfile.ZipFile, "writestr", publish_first):
                with self.assertRaises(FileExistsError):
                    freeze(root, other)
            self.assertEqual(other.read_bytes(), b"previously accepted")

    def test_snapshot(self):
        freeze = runpy.run_path(str(Path(__file__).with_name("snapshot-ios.py")))["freeze"]
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            (root / "WWP.xcodeproj").mkdir()
            (root / "WWP.xcodeproj/project.pbxproj").write_bytes(b"project")
            (root / "WWP").mkdir()
            code = root / "WWP/App.swift"
            code.write_bytes(b"one")
            (root / "WWP/.env").write_bytes(b"excluded")
            archive = root / "one.zip"
            digest = freeze(root, archive)
            self.assertEqual(digest, freeze(root, root / "two.zip"))
            with zipfile.ZipFile(archive) as source:
                self.assertEqual(set(source.namelist()), {
                    "apps/apple/WWP/App.swift", "apps/apple/WWP.xcodeproj/project.pbxproj"})
            with self.assertRaises(FileExistsError):
                freeze(root, archive)
            marker = root / "WWPSource.sha256"
            check = delivery["check_source"]
            with self.assertRaises(ValueError):
                check(root, archive, True)
            marker.write_bytes((digest + "\n").encode())
            check(root, archive, True)
            code.write_bytes(b"two")
            changed = root / "changed.zip"
            freeze(root, changed)
            with self.assertRaises(ValueError):
                check(root, changed, False)
            with self.assertRaises(ValueError):
                check(root, root / "missing.zip", False)


if __name__ == "__main__":
    unittest.main()
