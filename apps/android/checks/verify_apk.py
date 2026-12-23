"""Check a WWP Android test APK against the previously delivered APK."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import zipfile


def check(condition, message):
    if not condition:
        raise ValueError(message)


def inspect(apk, tools):
    def run(tool, *args):
        suffix = (".bat" if tool == "apksigner" else ".exe") if os.name == "nt" else ""
        return subprocess.check_output([tools / (tool + suffix), *args, apk], encoding="utf-8")

    badging = run("aapt2", "dump", "badging")
    match = re.search(r"^package: name='local\.wwp\.cinema' versionCode='(\d+)' versionName='([^']+)'", badging, re.M)
    check(match, "Unexpected package or fixture build")
    launchers = re.findall(r"^launchable-activity: name='([^']+)'", badging, re.M)
    check(launchers == ["local.wwp.cinema.CatalogActivity"], "Unexpected launcher")
    certs = run("apksigner", "verify", "--print-certs")
    digest = re.findall(r"^(?:V\d+(?:\.\d+)? Signer:|Signer #\d+) certificate SHA-256 digest: ([a-fA-F0-9]{64})$", certs, re.M)
    check(len(digest) == 1, "Expected one verified signer")
    return int(match[1]), match[2], digest[0]


def verify(previous, apk, tools, expected):
    old_code, old_version, old_cert = inspect(previous, tools)
    code, version, cert = inspect(apk, tools)
    check(version == expected and code > old_code, "Wrong version or non-increasing Android version code")
    check(cert == old_cert, "Signing certificate differs from previous APK")
    required = {"auth/email-login", "auth/check", "登录影库", "邮箱地址", "Llocal/wwp/cinema/LoginIdentityKt;"}
    forbidden = {"auth/login", "家庭站", "云端站", "通行码", "本地片库"}
    with zipfile.ZipFile(apk) as archive:
        check(archive.testzip() is None, "Corrupt APK")
        for name in archive.namelist():
            check(not name.lower().endswith((".mp4", ".srt")), "Unexpected sample media")
            if re.fullmatch(r"classes\d*\.dex", name):
                data = archive.read(name)
                required = {s for s in required if s.encode() not in data}
                check(not any(s.encode() in data for s in forbidden), "Found legacy login or local library marker")
    check(not required, f"Missing application markers: {sorted(required)}")
    print(f"PASS {old_version} ({old_code}) -> {version} ({code}), same signer, catalog launcher, email login markers")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path)
    parser.add_argument("apk", type=Path)
    parser.add_argument("--build-tools", type=Path, required=True)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    verify(args.previous, args.apk, args.build_tools, args.version)
