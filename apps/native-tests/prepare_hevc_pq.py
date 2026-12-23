"""Generate a silent 24-second HEVC Main 10 PQ staircase for the playback fixture."""
import argparse
import platform
import struct
import subprocess
from pathlib import Path


def pq_code(nits):
    # ST 2084, 10-bit limited-range luma.
    value = (nits / 10000) ** (2610 / 16384)
    pq = ((3424 / 4096 + 2413 / 128 * value) / (1 + 2392 / 128 * value)) ** (2523 / 32)
    return round(64 + 876 * pq)


def generate(output, highlights=False):
    if output.exists():
        raise FileExistsError(output)
    encoders = subprocess.check_output(["ffmpeg", "-hide_banner", "-encoders"], text=True)
    if platform.system() == "Darwin" and "hevc_videotoolbox" in encoders:
        codec = ["-c:v", "hevc_videotoolbox", "-pix_fmt", "p010le", "-b:v", "8M"]
    elif "libx265" in encoders:
        codec = ["-c:v", "libx265", "-pix_fmt", "yuv420p10le", "-preset", "ultrafast", "-crf", "18"]
    else:
        raise RuntimeError("FFmpeg needs hevc_videotoolbox on macOS or 10-bit libx265")
    levels = [0, 10, 50, 100, 400, 600, 800, 1000] if highlights else [0, 0.1, 1, 10, 50, 100, 400, 1000]
    row = b"".join(struct.pack("<H", pq_code(nits)) * 480 for nits in levels)
    frame = row * 2160 + struct.pack("<H", 512) * (3840 * 2160 // 2)
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-n", "-f", "rawvideo",
                    "-s", "3840x2160", "-pix_fmt", "yuv420p10le", "-r", "24", "-i", "pipe:0",
                    "-vf", "loop=loop=575:size=1:start=0,scroll=h=0.003125", "-frames:v", "576",
                    *codec, "-profile:v", "main10", "-color_range", "tv", "-color_primaries", "bt2020",
                    "-color_trc", "smpte2084", "-colorspace", "bt2020nc", "-tag:v", "hvc1",
                    "-g", "48", "-bsf:v", "hevc_metadata=colour_primaries=9:transfer_characteristics=16:matrix_coefficients=9",
                    "-movflags", "+faststart", output], input=frame, check=True, timeout=300)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--highlights", action="store_true")
    args = parser.parse_args()
    generate(args.output, args.highlights)
