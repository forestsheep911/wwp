"""Run synthetic range comparisons on macOS. No remote video or credentials."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread, Lock
import sys
import re
rolling = sys.argv[1:] == ["--rolling"]
reserve = sys.argv[1:2] == ["--reserve"]
scale = reserve or sys.argv[1:2] == ["--scale"]
repeat_dip = sys.argv[1:] == ["--repeat-dip"]
patience = scale or repeat_dip or sys.argv[1:] == ["--patience"]
startup = patience or sys.argv[1:] == ["--startup"]
sustain = sys.argv[1:] == ["--sustain"]
budget = sustain or sys.argv[1:] == ["--budget"]
scrub = startup or budget or sys.argv[1:] == ["--scrub"]
playback = scrub or sys.argv[1:] == ["--playback"]
import subprocess
import time

root = Path(__file__).resolve().parent
sample = root.parent / "WWP/scene0.mp4"
data = sample.read_bytes()
lock = Lock()
bottleneck = Lock()


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def handle(self):
        try:
            super().handle()
        except ConnectionResetError:
            # AVPlayer may close a keep-alive connection between requests.
            pass

    def log_message(self, *args):
        pass

    def do_GET(self):
        global active, peak
        scenario = self.path.split("/")[1]
        lo, hi = map(int, re.fullmatch(r"bytes=(\d+)-(\d+)", self.headers["Range"]).groups())
        with lock:
            ports.add(self.client_address[1])
            requests.append((lo, hi, self.headers.get("If-Range")))
            active += 1
            peak = max(peak, active)
        try:
            if rolling:
                time.sleep(.10 + (hi-lo+1)/(4*1048576) + (1.5 if scenario == "straggler" and lo == 4*1048576 else 0))
            elif scenario in ("dip", "repeatDip"):
                with bottleneck:
                    time.sleep(4.65 if lo == 4 * 65536 or (scenario == "repeatDip" and lo == 6 * 65536) else .45)
            elif scenario == "midway":
                # Two slow spans separated by a recovery, per-connection delay.
                i = lo // 65536
                time.sleep(2.6 if 16 <= i < 35 else 1.9 if 47 <= i < 59 else .02)
            elif scenario == "lateSlow":
                time.sleep(.45 if lo < 7*65536 else 3.8)
            elif scenario == "perLane":
                time.sleep(1.1)
            elif scenario == "shared":
                with bottleneck:
                    time.sleep(.14)
            elif scenario == "limited" or (scenario == "slowFirst" and len(ports) == 1):
                time.sleep(.14)
            else:
                time.sleep(.02)
            code = {"ignored": 200, "quota": 429, "busy": 529, "redirect": 302}.get(scenario, 206)
            body = data if code == 200 else data[lo:hi+1] if code == 206 else b""
            self.send_response(code)
            if code == 302:
                self.send_header("Location", "/healthy/other")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Content-Range", f"bytes {lo}-{hi}/{len(data) + (scenario == 'wrong')}")
            self.send_header("ETag", '"b"' if scenario == "changed" and lo else '"a"')
            self.end_headers()
            self.wfile.write(body)
            self.wfile.flush()
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        finally:
            with lock:
                active -= 1


def trial(scenario, mode, failure=None):
    global active, peak, ports, requests
    with lock:
        active, peak, ports, requests = 0, 0, set(), []
    result = subprocess.run([exe, str(server.server_port), sample, scenario, mode, *(["sustain" if sustain else "scrub"] if scrub else [])],
                            capture_output=True, text=True, timeout=155 if scenario == "midway" else 48 if patience else 26)
    deadline = time.monotonic() + 6
    while active and time.monotonic() < deadline:
        time.sleep(.02)
    assert active == 0 and peak >= 1
    print(result.stdout.strip(), "peak", peak, "connections", len(ports), flush=True)
    if failure:
        assert result.returncode == 1 and failure in result.stdout, result.stderr
        assert len(requests) == (2 if scenario == "changed" else 1)
        return
    assert result.returncode == 0, result.stderr
    if rolling:
        pos = 0
        for lo, hi, tag in sorted(requests):
            assert lo == pos and tag == ('"a"' if pos else None)
            pos = hi+1
        assert pos == len(data) and peak <= 4
        return
    if mode == "adaptive" and not playback:
        target = 2 if scenario == "limited" else 1
        assert f"final_lanes {target}" in result.stdout
        assert peak == (2 if scenario in ("limited", "shared") else 1)
    if playback:
        if scale:
            assert peak <= int(mode[-1])
            assert len({lo for lo, _, _ in requests}) == len(requests)
            assert int(result.stdout.split()[-1]) <= 12
            return
        if scrub:
            assert "peak_blocks" in result.stdout and int(result.stdout.split()[-1]) <= 12
            if mode != "cancel":
                assert peak <= (1 if mode.startswith("single") else 2)
            return
        assert peak <= (1 if mode.startswith("single") else 2)
        assert len({lo for lo, _, _ in requests}) == len(requests)
        return
    assert sorted(requests) == [(i, min(len(data), i+65536)-1, '"a"' if i else None)
                                for i in range(0, len(data), 65536)]
    assert peak <= (2 if mode in ("dual", "adaptive") else 1)
    assert len(ports) <= (1 if scenario == "healthy" or mode == "single" else 3 if mode in ("dual", "adaptive") else 2)


with TemporaryDirectory() as temp, ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
    exe = Path(temp) / "probe"
    subprocess.run(["swiftc", "-parse-as-library", "-swift-version", "6", *(["-D","ROLLING_LAB",root / "Rolling.swift"] if rolling else ["-D","PLAYER_LAB",root / "Playback.swift"] if playback else ["-warnings-as-errors"]),
                    root / "RangeLab.swift", "-o", exe], check=True)
    if scrub or rolling:
        long_sample = Path(temp) / "long.mp4"
        subprocess.run(["ffmpeg","-v","error","-stream_loop","24","-i",sample,
                        "-c","copy","-movflags","+faststart",long_sample],check=True)
        sample = long_sample
        data = sample.read_bytes()
    thread = Thread(target=server.serve_forever)
    thread.start()
    try:
        if rolling:
            for scenario in ("even", "straggler"):
                for mode in ("batch1","rolling1","rolling2","rolling4","rolling8"):
                    trial(scenario, mode)
            sys.exit(0)
        if scale:
            if len(sys.argv) == 4 and sys.argv[2] == "midway" and sys.argv[3] in ("1","2","3","4"):
                trial("midway", "scale"+sys.argv[3])
                sys.exit(0)
            for scenario in sys.argv[2:] or ("healthy", "shared", "perLane", "repeatDip", "lateSlow"):
                for mode in (("scaleReserve2", "scaleReserve4") if reserve else ("scale1", "scale2", "scale4")):
                    trial(scenario, mode)
            sys.exit(0)
        if repeat_dip:
            for scenario in ("dip", "repeatDip"):
                for mode in (("singleCap4",) if scenario == "dip" else ("singleCap5", "singleCap15")):
                    trial(scenario, mode)
            sys.exit(0)
        if patience:
            for scenario in ("dip", "healthy"):
                for mode in ("singleCap5", "singleCap15", "singleSmart"):
                    trial(scenario, mode)
            sys.exit(0)
        if startup:
            for scenario in ("dip", "healthy"):
                for mode in ("singleNow","singleSmart","singleSteady","singleSystem"):
                    trial(scenario, mode)
            sys.exit(0)
        if scrub:
            for scenario in ("limited","shared","healthy"):
                policies = ("singleFinal","adaptiveFinal","hintFinal","gateFinal") if budget else ("singleFinal","adaptiveFinal","adaptive","cancel")
                if sustain:
                    policies = ("gateFinal","pacedFinal")
                for policy in policies:
                    trial(scenario, policy)
            sys.exit(0)
        if playback:
            for scenario in ("limited","shared","slowFirst","healthy"):
                for policy in ("single","adaptive"):
                    trial(scenario, policy)
            sys.exit(0)
        for scenario in ("healthy", "slowFirst", "limited", "shared"):
            for policy in ("single", "renew", "dual", "adaptive"):
                trial(scenario, policy)
        for scenario, reason in dict(ignored="sequential", wrong="invalid", changed="invalid",
                                     quota="throttled", busy="throttled", redirect="invalid").items():
            trial(scenario, "dual", reason)
    finally:
        server.shutdown()
        thread.join()
