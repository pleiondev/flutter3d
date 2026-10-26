#!/usr/bin/env python3
"""Runs the cold starts `tool/first_frame.sh` built, and writes the report.

    python3 tool/first_frame.py --builds <dir> --runs 5 --out <report.md> \\
        --commit <sha> --flutter <version>

`<dir>` holds four `flutter build web` outputs, `cube-webgpu`, `cube-webgl`,
`viewer-webgpu` and `viewer-webgl`; `tool/first_frame.sh` makes them. Each
case below is one of them with the warm-up on (`?warmup=1`) or off
(`?warmup=0`): eight cases, `--runs` cold starts each, interleaved.

## What is measured, and from where

Every time is milliseconds from the navigation's start
(`performance.timeOrigin`), the moment Chrome began asking for the page, read
in the page with `performance.now()`. The page is served from localhost, so
the network is nearly free and what is left is the browser's and the
engine's own work: fetching and compiling `main.dart.js`, Flutter's start,
opening the GPU device, compiling the pipelines, uploading, drawing.

- **first frame**: the first frame of the scene presented. The entry point
  marks the first frame the view draws (for the viewer, the frame after the
  model went into the scene) once Flutter has finished that frame; the
  page's script then waits for the next `requestAnimationFrame`, the first
  moment after the browser has had the chance to put that frame on screen,
  and takes the time there. So the number errs late by at most one frame.
- **flutter**: Flutter's own first frame (`flutter-first-frame`), the
  placeholder over the view, for the part of the start that is not ours.
- **device**: the view's `onCreated`, the device open and the scene handed
  over (the cube page only; the viewer's is inside the widget).
- **glb**: when the model's last byte arrived (Resource Timing), and
  **decoded** when the viewer said the model was in the scene.
- **warmed**: when the warm-up reported its last slice (cube, warm-up on).
- **worst after**: the longest `requestAnimationFrame` interval in the
  three seconds after the first frame, which is where a warm-up that did
  not happen shows as a stall on the first draw of each pipeline.
- **fetched MB**: the page's own files it fetched by the first frame (the
  script and the parts it loaded, the shader bundle, fonts), served
  uncompressed; CanvasKit and the model are left out.

The backend is what the page asked a canvas for (`webgpu` or `webgl2`), and
for the cube page also what the opened device says it is; a WebGPU build
that fell back to WebGL2 is reported as such, never averaged in.

Chrome is the one `golden_web.py` drives, headless, with its flags: the
machine's Metal GPU behind both WebGL2 (ANGLE) and WebGPU (Dawn). A fresh
profile each run, under `$TMPDIR`, so no cache of any kind is warm.

## The model

`model.glb` is written here, deterministically, before the first run: a
UV sphere of 181 x 181 vertices (positions, normals, texture coordinates,
32-bit indices) and a 1024 x 1024 RGB base colour PNG of noise that does
not compress. About 5.0 MB, most of it the texture, which is the shape a
product model on a page has.
"""

import argparse
import datetime
import http.server
import json
import math
import os
import platform
import random
import shutil
import statistics
import struct
import subprocess
import sys
import tempfile
import threading
import time
import zlib

CHROME = (os.environ.get("CHROME_EXECUTABLE", ""),
          "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
          "/usr/bin/google-chrome", "/usr/bin/chromium")

# The same as golden_web.py's: a real GPU behind WebGL2 and WebGPU, a page
# never throttled for being out of sight, and no keychain dialog.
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
    "--no-default-browser-check",
    "--window-size=1280,900",
)

RUN_TIMEOUT = 90.0
SETTLE_MS = 3000

PAGE_SCRIPT = """
<script>
(function () {
  var marks = [];
  var contexts = [];
  function watch(proto) {
    if (!proto || !proto.getContext) return;
    var original = proto.getContext;
    proto.getContext = function (type) {
      if (contexts.indexOf(type) < 0) contexts.push(type);
      return original.apply(this, arguments);
    };
  }
  watch(window.HTMLCanvasElement && HTMLCanvasElement.prototype);
  watch(window.OffscreenCanvas && OffscreenCanvas.prototype);

  var frames = [];
  var last = null;
  function tick(t) {
    if (last !== null) frames.push([t, t - last]);
    last = t;
    requestAnimationFrame(tick);
  }
  requestAnimationFrame(tick);

  var sent = false;
  function send() {
    if (sent) return;
    sent = true;
    var resources = performance.getEntriesByType('resource').map(function (r) {
      return {name: r.name, end: r.responseEnd, bytes: r.encodedBodySize};
    });
    fetch('/report', {method: 'POST', body: JSON.stringify({
      marks: marks, contexts: contexts, frames: frames, resources: resources,
    })});
  }
  window.addEventListener('flutter-first-frame', function () {
    marks.push(['flutter', performance.now(), '']);
  });
  window.__firstFrame = function (name, detail) {
    marks.push([name, performance.now(), detail]);
    if (name === 'presented') {
      requestAnimationFrame(function () {
        marks.push(['first frame', performance.now(), '']);
        setTimeout(send, SETTLE);
      });
    }
    if (name === 'failed') setTimeout(send, 100);
  };
  setTimeout(send, TIMEOUT);
})();
</script>
"""


def write_glb(path):
    """The model: a dense sphere and a texture that does not compress."""
    rings, segments = 180, 180
    positions, normals, uvs = bytearray(), bytearray(), bytearray()
    for i in range(rings + 1):
        theta = math.pi * i / rings
        for j in range(segments + 1):
            phi = 2.0 * math.pi * j / segments
            n = (math.sin(theta) * math.cos(phi), math.cos(theta),
                 math.sin(theta) * math.sin(phi))
            # Rounded so the file is the same on every machine's libm.
            n = tuple(round(c, 6) for c in n)
            positions += struct.pack("<3f", *(0.5 * c for c in n))
            normals += struct.pack("<3f", *n)
            uvs += struct.pack("<2f", j / segments, i / rings)
    indices = bytearray()
    row = segments + 1
    for i in range(rings):
        for j in range(segments):
            a, b = i * row + j, (i + 1) * row + j
            indices += struct.pack("<6I", a, b, a + 1, a + 1, b, b + 1)
    vertex_count = (rings + 1) * (segments + 1)

    size = 1024
    noise = random.Random(45).randbytes(size * size * 3)
    raw = b"".join(b"\x00" + noise[y * size * 3:(y + 1) * size * 3]
                   for y in range(size))

    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))
    png = (b"\x89PNG\r\n\x1a\n"
           + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
           + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))

    blobs = [bytes(positions), bytes(normals), bytes(uvs), bytes(indices), png]
    views, binary = [], bytearray()
    for blob in blobs:
        views.append({"buffer": 0, "byteOffset": len(binary),
                      "byteLength": len(blob)})
        binary += blob
        binary += b"\x00" * (-len(binary) % 4)
    for view in views[:3]:
        view["target"] = 34962
    views[3]["target"] = 34963
    gltf = {
        "asset": {"version": "2.0", "generator": "tool/first_frame.py"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": [{"mesh": 0, "name": "model"}],
        "meshes": [{"primitives": [{
            "attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2},
            "indices": 3, "material": 0}]}],
        "materials": [{"name": "noise", "pbrMetallicRoughness": {
            "baseColorTexture": {"index": 0}, "metallicFactor": 0.0,
            "roughnessFactor": 0.6}}],
        "textures": [{"source": 0, "sampler": 0}],
        "samplers": [{"magFilter": 9729, "minFilter": 9987}],
        "images": [{"bufferView": 4, "mimeType": "image/png"}],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": vertex_count,
             "type": "VEC3", "min": [-0.5, -0.5, -0.5], "max": [0.5, 0.5, 0.5]},
            {"bufferView": 1, "componentType": 5126, "count": vertex_count,
             "type": "VEC3"},
            {"bufferView": 2, "componentType": 5126, "count": vertex_count,
             "type": "VEC2"},
            {"bufferView": 3, "componentType": 5125,
             "count": len(indices) // 4, "type": "SCALAR"},
        ],
        "bufferViews": views,
        "buffers": [{"byteLength": len(binary)}],
    }
    text = json.dumps(gltf, separators=(",", ":")).encode()
    text += b" " * (-len(text) % 4)
    body = (struct.pack("<II", len(text), 0x4E4F534A) + text
            + struct.pack("<II", len(binary), 0x004E4942) + bytes(binary))
    with open(path, "wb") as out:
        out.write(struct.pack("<III", 0x46546C67, 2, 12 + len(body)) + body)
    return 12 + len(body), vertex_count, len(indices) // 12


class Handler(http.server.SimpleHTTPRequestHandler):
    reports = []

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        Handler.reports.append(json.loads(self.rfile.read(length) or b"{}"))
        self.send_response(200)
        self.end_headers()

    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()

    def log_message(self, *args):
        pass


def chrome_binary():
    for path in CHROME:
        if path and os.path.exists(path):
            return path
    sys.exit("no Chrome found")


def stage(builds, staging, glb):
    """Copies each build with the page script in its head and the model."""
    script = (PAGE_SCRIPT.replace("SETTLE", str(SETTLE_MS))
              .replace("TIMEOUT", str(int((RUN_TIMEOUT - 10) * 1000))))
    for name in sorted(os.listdir(builds)):
        source = os.path.join(builds, name)
        if not os.path.isdir(source):
            continue
        target = os.path.join(staging, name)
        shutil.copytree(source, target)
        index = os.path.join(target, "index.html")
        html = open(index).read()
        # Each build is served from a folder of its own, so its base moves
        # there; otherwise it asks the server's root for main.dart.js.
        html = html.replace('<base href="/">', f'<base href="/{name}/">', 1)
        open(index, "w").write(html.replace("<head>", "<head>" + script, 1))
        shutil.copy(glb, os.path.join(target, "model.glb"))


def run_once(port, page, warm, scratch):
    Handler.reports.clear()
    profile = tempfile.mkdtemp(prefix="first-frame-chrome-", dir=scratch)
    url = f"http://127.0.0.1:{port}/{page}/index.html?warmup={1 if warm else 0}"
    process = subprocess.Popen(
        [chrome_binary(), *FLAGS, f"--user-data-dir={profile}", url],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        deadline = time.time() + RUN_TIMEOUT
        while time.time() < deadline and not Handler.reports:
            time.sleep(0.1)
    finally:
        process.terminate()
        try:
            process.wait(timeout=10)
        except subprocess.TimeoutExpired:
            process.kill()
        shutil.rmtree(profile, ignore_errors=True)
    return Handler.reports[0] if Handler.reports else None


def read(report):
    """One run's numbers, or the reason it has none."""
    if report is None:
        return {"error": "no report within the timeout"}
    marks = {}
    for name, at, detail in report["marks"]:
        marks.setdefault(name, (at, detail))
    if "failed" in marks:
        return {"error": f"failed: {marks['failed'][1][:200]}"}
    if "first frame" not in marks:
        return {"error": "no first frame within the timeout"}
    first = marks["first frame"][0]
    out = {"first": first, "contexts": report["contexts"]}
    for key, name in (("flutter", "flutter"), ("device", "created"),
                      ("decoded", "loaded"), ("warmed", "warmed")):
        if name in marks:
            out[key] = marks[name][0]
    if "created" in marks:
        out["backend"] = marks["created"][1]
    glb = [r for r in report["resources"] if r["name"].endswith("model.glb")]
    if glb:
        out["glb"] = glb[0]["end"]
    # What the page fetched of its own before the numbers were sent: the
    # script, its parts and the shader bundle, not CanvasKit and not the
    # model. Served uncompressed, so these are the files' bytes.
    out["fetched"] = sum(r["bytes"] or 0 for r in report["resources"]
                         if "/canvaskit/" not in r["name"]
                         and not r["name"].endswith("model.glb"))
    after = [d for t, d in report["frames"] if first < t <= first + SETTLE_MS]
    out["worst"] = max(after) if after else None
    return out


def backend_of(run, asked):
    if "backend" in run:
        return {"webgl": "WebGL2", "webgpu": "WebGPU"}.get(
            run["backend"], run["backend"])
    if "webgpu" in run["contexts"]:
        return "WebGPU"
    if "webgl2" in run["contexts"]:
        return "WebGL2"
    return asked


def median(values):
    values = [v for v in values if v is not None]
    return statistics.median(values) if values else None


def ms(value):
    return "—" if value is None else f"{value:,.0f}"


def machine():
    try:
        chip = subprocess.run(["sysctl", "-n", "machdep.cpu.brand_string"],
                              capture_output=True, text=True).stdout.strip()
        model = subprocess.run(["sysctl", "-n", "hw.model"],
                               capture_output=True, text=True).stdout.strip()
        return f"{model}, {chip}, macOS {platform.mac_ver()[0]}"
    except OSError:
        return platform.platform()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--builds", required=True)
    parser.add_argument("--runs", type=int, default=5)
    parser.add_argument("--out", required=True)
    parser.add_argument("--commit", default="?")
    parser.add_argument("--flutter", default="?")
    args = parser.parse_args()
    # Resolved before the server moves into the staging folder.
    args.out = os.path.abspath(args.out)
    args.builds = os.path.abspath(args.builds)

    scratch = tempfile.mkdtemp(prefix="first-frame-")
    staging = os.path.join(scratch, "pages")
    os.makedirs(staging)
    glb = os.path.join(scratch, "model.glb")
    glb_bytes, vertices, triangles = write_glb(glb)
    stage(args.builds, staging, glb)

    os.chdir(staging)
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    port = server.server_address[1]
    threading.Thread(target=server.serve_forever, daemon=True).start()

    chrome_version = subprocess.run([chrome_binary(), "--version"],
                                    capture_output=True, text=True).stdout.strip()
    load = os.getloadavg()

    cases = [(page, backend, warm)
             for page in ("cube", "viewer")
             for backend in ("webgl", "webgpu")
             for warm in (True, False)]
    runs = {case: [] for case in cases}
    for n in range(args.runs):
        for case in cases:
            page, backend, warm = case
            result = read(run_once(port, f"{page}-{backend}", warm, scratch))
            runs[case].append(result)
            shown = (f"{result['first']:.0f} ms" if "first" in result
                     else result["error"])
            print(f"run {n + 1}/{args.runs} {page:<6} {backend:<6} "
                  f"warmUp={'on ' if warm else 'off'}  {shown}", flush=True)
    server.shutdown()

    sizes = {}
    for name in sorted(os.listdir(staging)):
        # main.dart.js and the parts dart2js splits off it.
        folder = os.path.join(staging, name)
        scripts = [os.path.join(folder, f) for f in sorted(os.listdir(folder))
                   if f.startswith("main.dart.js")]
        if scripts:
            data = [open(script, "rb").read() for script in scripts]
            sizes[name] = (sum(len(d) for d in data),
                           sum(len(zlib.compress(d, 9)) for d in data))

    lines = [
        "# Time to first frame: Chrome",
        "",
        f"Written by `tool/first_frame.sh` on {datetime.date.today()} at "
        f"`{args.commit}`. A cold start in headless Chrome, from the "
        "navigation to the first frame of the scene presented, for "
        "`flutter3d_app`'s example (its cube) and for a `ModelViewer3D` "
        f"of a {glb_bytes / 1e6:.1f} MB GLB ({vertices:,} vertices, "
        f"{triangles:,} triangles, a 1024 x 1024 PNG), each with the view's "
        f"warm-up on and off. {args.runs} runs a case, a fresh Chrome profile "
        "each, the page served from localhost; milliseconds from the "
        "navigation's start, the median and the range. See "
        "`tool/first_frame.py` for what each column is read from.",
        "",
        "| page | backend | warmUp | first frame | range | flutter | device | glb | decoded | warmed | worst after | fetched MB |",
        "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |",
    ]
    failures = []
    for case in cases:
        page, backend, warm = case
        asked = "WebGPU" if backend == "webgpu" else "WebGL2"
        good = [r for r in runs[case] if "first" in r]
        failures += [(case, r["error"]) for r in runs[case] if "error" in r]
        if not good:
            lines.append(f"| {page} | {asked} | {'on' if warm else 'off'} | "
                         "no run reached a frame | | | | | | | | |")
            continue
        backends = sorted({backend_of(r, asked) for r in good})
        firsts = [r["first"] for r in good]
        label = "the example" if page == "cube" else "ModelViewer3D"
        lines.append(
            f"| {label} | {', '.join(backends)} | {'on' if warm else 'off'} | "
            f"**{ms(median(firsts))}** | {ms(min(firsts))}–{ms(max(firsts))} | "
            f"{ms(median(r.get('flutter') for r in good))} | "
            f"{ms(median(r.get('device') for r in good))} | "
            f"{ms(median(r.get('glb') for r in good))} | "
            f"{ms(median(r.get('decoded') for r in good))} | "
            f"{ms(median(r.get('warmed') for r in good))} | "
            f"{ms(median(r.get('worst') for r in good))} | "
            f"{median(r.get('fetched') for r in good) / 1e6:.1f} |")
    lines += [
        "",
        f"- browser: {chrome_version}, headless, `--use-angle=default` "
        "(Metal behind WebGL2 and WebGPU)",
        f"- machine: {machine()}",
        f"- Flutter {args.flutter}, `flutter build web --release` (dart2js); "
        "the WebGL2 rows are the `--dart-define=FLUTTER3D_WEBGPU=false` "
        "build, the WebGPU rows the build as it ships",
        "- `main.dart.js` with its parts per build, bytes and gzip -9: "
        + ", ".join(f"{name} {raw:,} ({gz:,})"
                    for name, (raw, gz) in sizes.items()),
        f"- host load average when the runs began: "
        f"{load[0]:.2f}, {load[1]:.2f}, {load[2]:.2f}",
    ]
    if failures:
        lines += ["", "Runs that reached no frame:", ""]
        lines += [f"- {page} {backend} warmUp={'on' if warm else 'off'}: {error}"
                  for (page, backend, warm), error in failures]
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w") as out:
        out.write("\n".join(lines) + "\n")
    print(f"report written to {args.out}")
    shutil.rmtree(scratch, ignore_errors=True)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
