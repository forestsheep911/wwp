"""Create the small local VOD fixture from the original shared sample on macOS or Windows."""
from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
output = root / ".local-data" / "android" / "hls-vod"
ffmpeg = shutil.which("ffmpeg")
if not ffmpeg:
    raise SystemExit("FFmpeg with libx264 is required to prepare the HLS fixture")


def validate(folder):
    manifest = (folder / "index.m3u8").read_text(encoding="utf-8")
    parts = [line for line in manifest.splitlines() if line and not line.startswith("#")]
    expected = [f"segment-{index:05d}.m4s" for index in range(7)]
    if parts != expected or '#EXT-X-MAP:URI="init.mp4"' not in manifest or "#EXT-X-ENDLIST" not in manifest:
        raise SystemExit("Unexpected fixture playlist. Existing files have not been replaced.")
    for filename in ["init.mp4", *parts]:
        if not (folder / filename).stat().st_size:
            raise SystemExit("Empty media fragment")


if not output.exists():
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        working = Path(tmp) / "vod"
        working.mkdir()
        subprocess.run([
            ffmpeg, "-nostdin", "-v", "error", "-i", str(root / "apps/apple/WWP/scene1.mp4"),
            "-c:v", "libx264", "-threads", "3", "-preset", "veryfast", "-g", "72", "-sc_threshold", "0",
            "-hls_time", "3", "-hls_list_size", "0", "-hls_segment_type", "fmp4",
            "-hls_segment_filename", "segment-%05d.m4s", "index.m3u8",
        ], cwd=working, check=True)
        validate(working)
        working.rename(output)
validate(output)
print("HLS fixture ready with 7 fragments")
