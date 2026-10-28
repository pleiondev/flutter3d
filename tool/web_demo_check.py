#!/usr/bin/env python3
"""Opens a game's web build in headless Chrome and fails on what it throws.

    python3 tool/web_demo_check.py --build apps/flutter3d_demo_dungeon/build/web
    python3 tool/web_demo_check.py --build <dir> --backend webgpu --seconds 60
    python3 tool/web_demo_check.py --build <dir> --shot $TMPDIR/frame.png
    python3 tool/web_demo_check.py --build site/dist --path demo/shooter/
    python3 tool/web_demo_check.py --build site/dist \
        --path 'showcase/#/p/model-viewer' \
        --expect showcase/assets/packages/flutter3d_samples/assets/RobotExpressive.glb
    python3 tool/web_demo_check.py --selftest

**`--expect` names a file the page has to fetch.** The showcase's
`model-viewer` page reads its robot over HTTP from beside the page, a URL
resolved from `Uri.base`, and only a browser has that base: `--expect` with
the file's path under the served directory fails the check unless the page
asked for it and was answered 200. It may be given more than once.

**The check the demos' compiler never had.** `flutter test --platform chrome`
compiles with dart2js, so every WebGL test passed against a compiler the site
did not ship once it shipped dart2wasm, and the shooter and the platformer
went out throwing on their first frame. This runs the build itself — whatever
`flutter build web` made it with, `--wasm` or not — for `--seconds` of real
time and reads what the page says: an uncaught exception, an error the page
logs, or what a release build's Flutter prints when a frame threw (with
`print`, so a log rather than an error) fails it. A file the page asked for
and did not get is reported and does not fail it: the games ask for an
optional shader bundle and a lightmap before falling back to what they
carry.

The first-frame throw that kept the demos on dart2js
(`framebufferTexture2D: parameter 4 is not of type 'WebGLTexture'`) does not
come back under this check on 2026-10-28's tree: the crypt and the runner
draw their first frames on WebGL2 from a `--wasm` build, on the Mac's GPU
and on SwiftShader alike.

**Which backend.** `--backend webgl` (the default) starts Chrome with WebGPU
switched off, so a build that tries WebGPU first falls back to WebGL2 as a
browser without it does; `--backend webgpu` leaves it on. The flags are
`golden_web.py`'s, so the GPU behind both is the machine's own and no
keychain prompt or background throttling reaches the person at it. Chrome is
driven over `--remote-debugging-pipe`, so nothing past the standard library
is needed and no port is opened but the page's own.

The page is served from a port on localhost with the cross-origin isolation
headers the site's server sends (the sound's WebAssembly needs
`SharedArrayBuffer`). `--shot` writes a screenshot taken at the end, for a
person to look at; the verdict does not read it.

Exit code 0 when nothing was thrown and every `--expect` file came, 1 when
something was thrown or an expected file did not come, 2 when the page
could not be run at all. `--selftest` runs the check on five pages of its
own — one that throws what the demos threw, one that prints what Flutter
prints for a frame that threw, one that only misses a file, and two held
to `--expect model.bin`, one fetching it and one fetching another file —
and exits 0 when it fails the first two and the last and passes the rest.
"""

import argparse
import base64
import functools
import http.server
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.parse

CHROME = (os.environ.get("CHROME_EXECUTABLE", ""),
          "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
          "/usr/bin/google-chrome", "/usr/bin/chromium")

# `golden_web.py`'s: a real GPU behind WebGL2 and WebGPU, nothing throttled,
# and a fresh profile kept away from the macOS keychain.
FLAGS = (
    "--headless=new",
    "--disable-gpu-sandbox",
    "--use-angle=default",
    "--enable-unsafe-swiftshader",
    "--disable-backgrounding-occluded-windows",
    "--disable-renderer-backgrounding",
    "--disable-background-timer-throttling",
    "--use-mock-keychain",
    "--password-store=basic",
    "--no-first-run",
    "--window-size=960,540",
)

EXTRA_FLAGS = tuple(os.environ.get("FLUTTER3D_WEB_CHROME_FLAGS", "").split())

# What Flutter prints when a frame, a build or a callback threw: the banner of
# the first report, the line of every one after it, and the JavaScript
# errors dart2wasm and dart2js hand on as they are.
FLUTTER_ERRORS = (
    "EXCEPTION CAUGHT BY",
    "Another exception was thrown",
    "Uncaught",
    "TypeError",
    "is not of type",
)


class _Handler(http.server.SimpleHTTPRequestHandler):
    """Serves the build as the site does: isolated, never cached."""

    extensions_map = {
        **http.server.SimpleHTTPRequestHandler.extensions_map,
        ".wasm": "application/wasm",
        ".mjs": "text/javascript",
        ".js": "text/javascript",
    }

    def end_headers(self):
        self.send_header("Cross-Origin-Opener-Policy", "same-origin")
        self.send_header("Cross-Origin-Embedder-Policy", "require-corp")
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, *_):
        pass


class _Pipe:
    """The DevTools protocol over Chrome's pipe: JSON messages, NUL-ended."""

    def __init__(self, write_fd, read_fd):
        self._out = os.fdopen(write_fd, "wb", buffering=0)
        self._in = os.fdopen(read_fd, "rb", buffering=0)
        self._next = 0
        self._buffer = b""
        self.events = []
        self._replies = {}
        self._lock = threading.Condition()
        threading.Thread(target=self._read, daemon=True).start()

    def _read(self):
        while True:
            chunk = self._in.read(65536)
            if not chunk:
                with self._lock:
                    self._lock.notify_all()
                return
            self._buffer += chunk
            while b"\0" in self._buffer:
                raw, self._buffer = self._buffer.split(b"\0", 1)
                message = json.loads(raw)
                with self._lock:
                    if "id" in message:
                        self._replies[message["id"]] = message
                    else:
                        self.events.append(message)
                    self._lock.notify_all()

    def send(self, method, params=None, session=None, wait=10.0):
        self._next += 1
        message = {"id": self._next, "method": method, "params": params or {}}
        if session:
            message["sessionId"] = session
        self._out.write(json.dumps(message).encode() + b"\0")
        deadline = time.time() + wait
        with self._lock:
            while self._next not in self._replies:
                left = deadline - time.time()
                if left <= 0:
                    raise TimeoutError(method)
                self._lock.wait(left)
            reply = self._replies.pop(self._next)
        if "error" in reply:
            raise RuntimeError(f"{method}: {reply['error']}")
        return reply.get("result", {})


def _chrome():
    for candidate in CHROME:
        if candidate and os.path.exists(candidate):
            return candidate
    sys.exit("tool/web_demo_check.py: no Chrome found; set CHROME_EXECUTABLE")


def _serve(directory):
    server = http.server.ThreadingHTTPServer(
        ("127.0.0.1", 0), functools.partial(_Handler, directory=directory))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def _describe(event):
    """A line for an event the verdict reads, or None for one it does not."""
    method = event.get("method")
    params = event.get("params", {})
    if method == "Runtime.exceptionThrown":
        details = params.get("exceptionDetails", {})
        thrown = details.get("exception", {}).get("description") or ""
        return ("thrown", f"{details.get('text', 'Uncaught')} {thrown}".strip())
    if method == "Runtime.consoleAPICalled":
        words = " ".join(
            str(arg.get("value", arg.get("description", "")))
            for arg in params.get("args", []))
        if params.get("type") == "error":
            return ("thrown", f"console.error: {words}")
        # A release build's Flutter prints what a frame threw with `print`,
        # which is a console log and not an error.
        if any(marker in words for marker in FLUTTER_ERRORS):
            return ("thrown", f"console: {words}")
        return None
    if method == "Log.entryAdded":
        entry = params.get("entry", {})
        text = entry.get("text", "")
        if entry.get("level") != "error":
            return None
        if text.startswith("Failed to load resource"):
            return ("missing", f"{text} {entry.get('url', '')}".strip())
        return ("thrown", text)
    return None


# A page that does what the demos once did on their first frame, and one
# that prints what Flutter prints for a frame that threw: `--selftest` holds
# the check to failing both, and to passing a page that only misses a file.
_SELFTEST_PAGES = {
    "throws": """<!doctype html><canvas id=c></canvas><script>
setTimeout(() => {
  const gl = document.getElementById('c').getContext('webgl2');
  gl.bindFramebuffer(gl.FRAMEBUFFER, gl.createFramebuffer());
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0,
      gl.TEXTURE_2D, {}, 0);
}, 300);
</script>""",
    "prints": """<!doctype html><script>
console.log('Another exception was thrown: Instance of JSException');
</script>""",
    "misses": """<!doctype html><script>fetch('absent.bin');</script>""",
    # Held to `--expect model.bin`: one page fetches it, one never does.
    "fetches": """<!doctype html><script>fetch('model.bin');</script>""",
    "ignores": """<!doctype html><script>fetch('other.bin');</script>""",
}


def _selftest():
    """Runs the check on the five pages; 0 when its verdicts are right."""
    expected = {"throws": 1, "prints": 1, "misses": 0, "fetches": 0,
                "ignores": 1}
    wrong = []
    for name, page in _SELFTEST_PAGES.items():
        directory = tempfile.mkdtemp(prefix=f"web-demo-check-{name}-")
        try:
            with open(os.path.join(directory, "index.html"), "w") as out:
                out.write(page)
            for served in ("model.bin", "other.bin"):
                with open(os.path.join(directory, served), "wb") as out:
                    out.write(b"\0" * 16)
            expect = (["--expect", "model.bin"]
                      if name in ("fetches", "ignores") else [])
            got = main(["--build", directory, "--seconds", "2", *expect])
        finally:
            shutil.rmtree(directory, ignore_errors=True)
        if got != expected[name]:
            wrong.append(f"{name}: exit {got}, wanted {expected[name]}")
    for line in wrong:
        print(f"SELFTEST WRONG: {line}")
    print("selftest " + ("fails" if wrong else "passes"))
    return 1 if wrong else 0


def main(argv):
    if argv == ["--selftest"]:
        return _selftest()
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--build", required=True,
                        help="a `flutter build web` output directory")
    parser.add_argument("--backend", choices=("webgl", "webgpu"),
                        default="webgl")
    parser.add_argument("--seconds", type=float, default=40.0,
                        help="how long the page runs before the verdict")
    parser.add_argument("--shot", help="where to write a closing screenshot")
    # A build made with `--base-href=/demo/<name>/` asks for its files under
    # that path, so it is opened where the site serves it: the directory the
    # site is built into, and the page's path inside it.
    parser.add_argument("--path", default="",
                        help="the page's path under --build, e.g. demo/shooter/ or "
                             "showcase/#/p/<id>")
    parser.add_argument("--expect", action="append", default=[],
                        help="a file under --build the page has to fetch "
                             "and get with status 200; may be repeated")
    args = parser.parse_args(argv)

    # A fragment (`showcase/#/p/<id>`) is the app's route, not a file.
    page = os.path.join(args.build, args.path.split("#")[0], "index.html")
    if not os.path.exists(page):
        print(f"tool/web_demo_check.py: {page} is not there", file=sys.stderr)
        return 2

    server = _serve(os.path.abspath(args.build))
    url = f"http://127.0.0.1:{server.server_address[1]}/{args.path}"
    profile = tempfile.mkdtemp(prefix="web-demo-check-")
    to_chrome_r, to_chrome_w = os.pipe()
    from_chrome_r, from_chrome_w = os.pipe()
    flags = list(FLAGS) + list(EXTRA_FLAGS)
    if args.backend == "webgl":
        flags.append("--disable-features=WebGPU,WebGPUService")

    # Chrome reads the protocol from its fd 3 and writes it to its fd 4.
    def child_fds():
        os.dup2(to_chrome_r, 3)
        os.dup2(from_chrome_w, 4)

    process = subprocess.Popen(
        [_chrome(), *flags, f"--user-data-dir={profile}",
         "--remote-debugging-pipe", "about:blank"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        # Kept open past the child's closing of the rest, which runs after
        # `child_fds` has put the two ends in place.
        pass_fds=(3, 4), preexec_fn=child_fds)
    os.close(to_chrome_r)
    os.close(from_chrome_w)
    pipe = _Pipe(to_chrome_w, from_chrome_r)
    try:
        target = pipe.send("Target.createTarget", {"url": "about:blank"})
        session = pipe.send(
            "Target.attachToTarget",
            {"targetId": target["targetId"], "flatten": True})["sessionId"]
        for domain in ("Runtime.enable", "Log.enable", "Page.enable",
                       "Network.enable"):
            pipe.send(domain, session=session)
        pipe.send("Page.navigate", {"url": url}, session=session)
        time.sleep(args.seconds)
        if args.shot:
            shot = pipe.send("Page.captureScreenshot", {"format": "png"},
                             session=session, wait=30.0)
            with open(args.shot, "wb") as out:
                out.write(base64.b64decode(shot["data"]))
    except (TimeoutError, RuntimeError, OSError) as failure:
        print(f"tool/web_demo_check.py: the page could not be run: {failure}",
              file=sys.stderr)
        return 2
    finally:
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
        server.shutdown()
        shutil.rmtree(profile, ignore_errors=True)

    seen = [line for line in map(_describe, pipe.events) if line]
    thrown = [text for kind, text in seen if kind == "thrown"]
    missing = [text for kind, text in seen if kind == "missing"]
    for text in missing:
        print(f"missing: {text}")
    for text in thrown:
        print(f"THROWN: {text}")
    # What the server answered 200 for, as paths under the served directory.
    fetched = {
        urllib.parse.urlsplit(
            event["params"]["response"]["url"]).path.lstrip("/")
        for event in pipe.events
        if event.get("method") == "Network.responseReceived"
        and event["params"]["response"].get("status") == 200
    }
    unfetched = [path for path in args.expect if path.lstrip("/") not in fetched]
    for path in unfetched:
        print(f"NOT FETCHED: {path}")
    for path in args.expect:
        if path not in unfetched:
            print(f"fetched: {path}")
    failed = bool(thrown or unfetched)
    verdict = "fails" if failed else "passes"
    print(f"{args.build} on {args.backend} for {args.seconds:.0f} s: {verdict}"
          f" ({len(thrown)} thrown, {len(missing)} missing,"
          f" {len(unfetched)} not fetched)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
