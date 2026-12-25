"""Use a disposable emulator with a fresh fixture install."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import threading
import time
from android_catalog import adb, screen, tap, package, login, key


class Site(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length", 0))) or b"{}")
        status = 200
        if self.path.endswith("/email-login"):
            status = 200 if body.get("password") == "sample" else 401
            data = dict(csrfToken="test")
        elif self.path.endswith("/check"):
            data = dict(role="member", csrfToken="test", member=dict(id="fixture", name="测试观众",
                        vipTypes=["bl"], contentScopes=["extras"]))
        elif self.path.endswith("/logout"):
            data = dict(ok=True)
        else:
            data = dict(results=[dict(assetKey=k, title=t, metadata=dict(catalogSection="extras", accessGroups=g))
                                 for k, t, g in [("1", "极夜之湖", []), ("2", "限定影片", ["bl"])]])
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.end_headers()
        self.wfile.write(json.dumps(data).encode())

    do_POST = do_GET


def click(label):
    tap(screen(label), label)


def fill(label, value):
    click(label)
    adb("shell", "input", "text", value)
    time.sleep(.35)
    if "mInputShown=true" in adb("shell", "dumpsys", "input_method"):
        key(4)


def save(pin, address="viewer@example.test"):
    fill("家长账号邮箱", address)
    fill("账号密码", "sample")
    fill("新 PIN（6 位数字）", pin)
    fill("再次输入 PIN", pin)
    click("保存并解锁")
    screen("选择专区", "BL 短剧")


def run():
    activity = package + "/local.wwp.cinema.CatalogActivity"
    adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER", "-n", activity)
    public = login(email=True, paged=False)
    assert "限定影片" not in public and "BL 短剧" not in public
    click("专区")
    save("120456")
    click("BL 短剧")
    assert "极夜之湖" not in screen("限定影片", "退出专区")
    print("private selection passed")
    key(3)
    time.sleep(1)
    adb("shell", "am", "start", "-W", "-a", "android.intent.action.MAIN", "-c",
        "android.intent.category.LAUNCHER", "-n", activity)
    assert "限定影片" not in screen("专区", "极夜之湖")
    click("专区")
    screen("解锁专区")
    click("忘记 PIN")
    save("734590")
    click("‹  返回片库")
    click("专区")
    fill("6 位家长 PIN", "120456")
    click("解锁")
    screen("PIN 不正确")
    fill("6 位家长 PIN", "734590")
    click("解锁")
    screen("选择专区", "BL 短剧")
    print("background lock, reset, old PIN refusal and unlock passed")


if __name__ == "__main__":
    with ThreadingHTTPServer(("127.0.0.1", 0), Site) as site:
        threading.Thread(target=site.serve_forever, daemon=True).start()
        adb("reverse", "--no-rebind", "tcp:18567", "tcp:" + str(site.server_port))
        try:
            run()
        finally:
            adb("reverse", "--remove", "tcp:18567")
            site.shutdown()
