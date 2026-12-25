"""Replay only technical metadata in the emulator. Never forward source URLs or IDs."""
from android_catalog import adb, package, serial
import json
import re
import subprocess
import sys


def project(index, result):
    source = result.get("metadata") or {}
    images = source.get("posters")
    if images is None:
        images = ((source.get("work") or {}).get("media") or {}).get("posters", [])
    metadata = {"display": {"title": f"Sample {index}"},
                "posterUrl": "/api/posters/deleted",
                "posters": [{"url": "/api/posters/image"}] if images else []}
    variants = []
    for j, version in enumerate(result.get("variants") or []):
        fields = version.get("metadata") or {}
        safe = {}
        for field in ("resolution", "videoCodec", "videoDynamicRange"):
            value = fields.get(field)
            if isinstance(value, str) and re.fullmatch(r"[a-zA-Z0-9 .+-]{1,24}", value):
                safe[field] = value
        for field in ("audioLanguages", "subtitleLanguages"):
            safe[field] = [code for code in fields.get(field) or [] if re.fullmatch(r"[a-zA-Z-]{1,16}", code)]
        for field in ("approximateSizeGb", "exactByteSize", "noSubtitles", "episodeNumber", "episodeEndNumber"):
            if isinstance(fields.get(field), (float, int, bool)):
                safe[field] = fields[field]
        variants.append({"assetKey": f"{index}-{j}", "label": f"Version {j}", "metadata": safe})
    return {"assetKey": f"item-{index}", "title": "Raw", "metadata": metadata, "variants": variants}


with open(sys.argv[1], encoding="utf-8") as handle:
    records = json.load(handle)["entries"].values()
rows = [project(i, entry["result"]) for i, entry in enumerate(records)]
apk = adb("shell", "pm", "path", package).strip().removeprefix("package:")
if not re.fullmatch(r"/data/app/[A-Za-z0-9_~./=-]+/base\.apk", apk):
    raise SystemExit("Install the fixture APK on a dedicated emulator")
result = subprocess.run(["adb", "-s", serial, "shell", "-T", "CLASSPATH=" + apk,
    "app_process", "/system/bin", "local.wwp.cinema.IndexChecks"],
    input=json.dumps(rows, allow_nan=False), capture_output=True, text=True, timeout=30, check=True)
expected = sum(bool(row["metadata"]["posters"]) for row in rows)
if f"Android decoded {len(rows)} records," not in result.stdout or f"and {expected} poster lists" not in result.stdout:
    raise AssertionError("Fixture returned unexpected counts")
print(result.stdout.strip())
