#!/usr/bin/env python3
"""Measures the web half of P5 in builds `tool/web_size.sh` made.

    python3 tool/web_size.py --builds <dir> [--commit <sha>] [--json]
        [--limit 5000000]

`<dir>` holds two `flutter build web --release --source-maps` outputs of
`flutter3d_app`'s example: `webgpu`, the build as it ships (WebGPU tried
first, WebGL2 where the browser has no WebGPU), and `webgl`, the build made
with `--dart-define=FLUTTER3D_WEBGPU=false`. Exits 1 when a page is over
the limit, 2 when the builds are not there.

## What a page is

What the browser fetches of the application's own to draw its first frame,
as P5 names it: `main.dart.js`, the shader bundle the opened device reads,
and the engine's wasm. Three pages:

- **WebGPU**: the shipping build in a browser with WebGPU.
- **WebGL2 fallback**: the shipping build in a browser without it.
- **WebGL2 only**: the `FLUTTER3D_WEBGPU=false` build.

**The shader bundle a device reads** is the project's, written by
`flutter3d_build`'s hook under `assets/flutter3d_generated/shaders/`: the
file of the backend's own section (`flutter3d.webgpu.f3dshaders`,
`flutter3d.webgl.f3dshaders`) where the build has one, else the bundle
holding every section (`flutter3d.f3dshaders`), which is what the devices
read in that order; on the WebGL2 pages also `engine_glsl.json`, the GLSL
headers the view reads for a plugin's materials, where the build ships it.

**The wasm** is the physics C core's (`flutter3d_physics_native`'s
`f3d_physics.wasm`), counted on every page whether or not the example
loads it, because P5 counts it and a page that simulates anything loads
it; and any other `.wasm` of the build's own outside `canvaskit/`.

**Not counted**: CanvasKit and Skwasm, `flutter.js`, fonts and the asset
manifests, which are Flutter's and the same for every application; and
the parts dart2js splits off `main.dart.js` (`main.dart.js_N.part.js`).
dart2js writes a part only for a deferred library, which is fetched when
the code calls its `loadLibrary()`: here, the shader tables WebGL2 and
WebGPU were compiled with, which a device loads only when the project's
bundle has no section of its own. They are listed with what they hold, so
a part that starts being loaded on the way to the first frame is seen.

## Gzip

Level 9, each file on its own, the header carrying no name and no time,
so the same bytes give the same number on any machine.

## The breakdown

`main.dart.js.map` (the build's `--source-maps`) attributes every byte of
`main.dart.js` to the Dart file it came from, as a source-map explorer
does; the bytes are summed per package, uncompressed, which is where a
table that should not be there shows first.
"""

import argparse
import gzip
import io
import json
import os
import re
import sys

LIMIT = 5_000_000
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
PHYSICS_WASM = os.path.join(ROOT, "packages", "flutter3d_physics_native",
                            "web", "f3d_physics.wasm")
SHADERS = os.path.join("assets", "flutter3d_generated", "shaders")


def gzipped(path):
    """The size of [path] gzipped at level 9, with no name and no time."""
    out = io.BytesIO()
    with open(path, "rb") as source, gzip.GzipFile(
            filename="", mode="wb", fileobj=out, compresslevel=9,
            mtime=0) as sink:
        sink.write(source.read())
    return len(out.getvalue())


def entry(path, label):
    return {"file": label, "bytes": os.path.getsize(path),
            "gzip": gzipped(path)}


def shader_bundle(build, backend):
    """The bundle a [backend] device reads in [build], or None."""
    for name in (f"flutter3d.{backend}.f3dshaders", "flutter3d.f3dshaders"):
        path = os.path.join(build, SHADERS, name)
        if os.path.exists(path):
            return path, f"{SHADERS}/{name}"
    return None


def wasm(build):
    found = []
    for directory, _, files in os.walk(build):
        relative = os.path.relpath(directory, build)
        if relative.split(os.sep)[0] == "canvaskit":
            continue
        for name in sorted(files):
            if name.endswith(".wasm"):
                path = os.path.join(directory, name)
                found.append((path, os.path.relpath(path, build)))
    if os.path.exists(PHYSICS_WASM) and not any(
            os.path.basename(p) == "f3d_physics.wasm" for p, _ in found):
        found.append((PHYSICS_WASM,
                      os.path.relpath(PHYSICS_WASM, ROOT)))
    return found


def page(build, backend, name):
    files = [entry(os.path.join(build, "main.dart.js"), "main.dart.js")]
    bundle = shader_bundle(build, backend)
    if bundle is not None:
        files.append(entry(*bundle))
    # WebGL2's view reads the engine's GLSL headers for a plugin's
    # materials, where the build ships them.
    headers = os.path.join(build, SHADERS, "engine_glsl.json")
    if backend == "webgl" and os.path.exists(headers):
        files.append(entry(headers, f"{SHADERS}/engine_glsl.json"))
    files += [entry(path, label) for path, label in wasm(build)]
    return {"page": name, "files": files,
            "gzip": sum(f["gzip"] for f in files),
            "bytes": sum(f["bytes"] for f in files)}


_VLQ = {c: i for i, c in enumerate(
    "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")}


def _segments(mappings):
    """Yields (line, column, source) for every segment naming a source."""
    source = 0
    for line, text in enumerate(mappings.split(";")):
        column = 0
        for segment in text.split(","):
            if not segment:
                continue
            values, shift, value = [], 0, 0
            for char in segment:
                digit = _VLQ[char]
                value += (digit & 31) << shift
                if digit & 32:
                    shift += 5
                else:
                    values.append(-(value >> 1) if value & 1 else value >> 1)
                    shift, value = 0, 0
            column += values[0]
            if len(values) >= 4:
                source += values[1]
                yield line, column, source
            else:
                yield line, column, None


def _package(source):
    """The package a source map's [source] path is in: the directory above
    its `lib/`, without a pub cache's version."""
    if "dart-sdk/" in source:
        return "(dart sdk)"
    match = re.search(r"([A-Za-z0-9_.\-]+)/lib/", source)
    if not match:
        return "(other)"
    return re.sub(r"-\d+\.\d+\.\d+.*$", "", match.group(1))


def breakdown(script):
    """Bytes of [script] by the package its source map names, largest
    first; None when the build has no map."""
    map_path = script + ".map"
    if not os.path.exists(map_path):
        return None
    with open(map_path, encoding="utf-8") as handle:
        source_map = json.load(handle)
    with open(script, encoding="utf-8", errors="replace") as handle:
        lines = handle.read().split("\n")
    sources = source_map["sources"]
    totals = {}
    segments = {}
    for line, column, source in _segments(source_map["mappings"]):
        segments.setdefault(line, []).append((column, source))
    for line, text in enumerate(lines):
        marks = segments.get(line, [])
        last = 0
        owner = None
        for column, source in marks:
            if column > last:
                key = _package(sources[owner]) if owner is not None \
                    else "(unmapped)"
                totals[key] = totals.get(key, 0) + column - last
            last, owner = column, source
        rest = len(text.encode("utf-8")) + 1 - last
        if rest > 0:
            key = _package(sources[owner]) if owner is not None \
                else "(unmapped)"
            totals[key] = totals.get(key, 0) + rest
    return sorted(totals.items(), key=lambda kv: -kv[1])


def parts(build):
    found = []
    for name in sorted(os.listdir(build)):
        if re.fullmatch(r"main\.dart\.js_\d+\.part\.js", name):
            path = os.path.join(build, name)
            item = entry(path, name)
            held = breakdown(path)
            item["holds"] = [kv for kv in (held or [])[:3]]
            found.append(item)
    return found


def models(path):
    """The asset build's report at [path], or None where there is none."""
    if not path or not os.path.exists(path):
        return None
    with open(path, encoding="utf-8") as source:
        return json.load(source)


def models_line(report):
    """One line of [models]' report, for the table's notes."""
    if report is None:
        return "- models: the asset build wrote no report"
    if not report.get("files"):
        return "- models: none (loaded when asked; not counted)"
    kinds = ", ".join(f"{k} {v:,}" for k, v in report["bytesByKind"].items()
                      if v)
    families = ", ".join(f"{k} {v:,}" for k, v in
                         report.get("textureBytesByFamily", {}).items())
    largest = report["files"][0]
    return (f"- models, loaded when asked and not counted: "
            f"{report['totalBytes']:,} bytes in {len(report['files'])} "
            f"files ({kinds}); textures by family: {families or 'none'}; "
            f"largest {largest['path'].split('/')[-1]} "
            f"{largest['bytes']:,}")


def mb(value):
    return f"{value / 1e6:.2f} MB"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--builds", required=True)
    parser.add_argument("--commit", default="")
    parser.add_argument("--limit", type=int, default=LIMIT)
    parser.add_argument("--json", action="store_true")
    # The asset build's report (`AssetBuildReport.toJson`, written beside
    # its cache): the models the build carries, by kind and by texture
    # family. Loaded when the code asks for them, so listed and not counted.
    parser.add_argument("--sizes", default="")
    args = parser.parse_args()

    gpu = os.path.join(args.builds, "webgpu")
    gl = os.path.join(args.builds, "webgl")
    for build in (gpu, gl):
        if not os.path.exists(os.path.join(build, "main.dart.js")):
            print(f"tool/web_size.py: no main.dart.js in {build}",
                  file=sys.stderr)
            return 2

    pages = [
        page(gpu, "webgpu", "WebGPU"),
        page(gpu, "webgl", "WebGL2 fallback"),
        page(gl, "webgl", "WebGL2 only"),
    ]
    report = {
        "commit": args.commit,
        "limit": args.limit,
        "pages": pages,
        "deferred": {"webgpu": parts(gpu), "webgl": parts(gl)},
        "models": models(args.sizes),
        "breakdown": {
            "webgpu": (breakdown(os.path.join(gpu, "main.dart.js"))
                       or [])[:12],
            "webgl": (breakdown(os.path.join(gl, "main.dart.js"))
                      or [])[:12],
        },
    }
    over = [p for p in pages if p["gzip"] > args.limit]

    if args.json:
        json.dump(report, sys.stdout, indent=2)
        print()
    else:
        commit = f" at `{args.commit}`" if args.commit else ""
        print(f"Web pages of flutter3d_app's example{commit}, gzip -9, "
              f"limit {args.limit:,} bytes")
        print()
        print("| page | gzip | bytes | files |")
        print("| --- | ---: | ---: | --- |")
        for p in pages:
            files = ", ".join(f"{f['file']} {f['gzip']:,}" for f in p["files"])
            print(f"| {p['page']} | **{p['gzip']:,}** ({mb(p['gzip'])}) | "
                  f"{p['bytes']:,} | {files} |")
        for build, found in report["deferred"].items():
            for part in found:
                holds = ", ".join(f"{k} {v:,}" for k, v in part["holds"])
                print(f"- deferred in the {build} build, not counted: "
                      f"{part['file']} {part['bytes']:,} bytes "
                      f"({part['gzip']:,} gzipped): {holds}")
        print(models_line(report["models"]))
        for build, rows in report["breakdown"].items():
            if rows:
                print(f"- main.dart.js of the {build} build by package: "
                      + ", ".join(f"{k} {v:,}" for k, v in rows))
    for p in over:
        print(f"tool/web_size.py: the {p['page']} page is {p['gzip']:,} "
              f"bytes gzipped, over the limit of {args.limit:,}",
              file=sys.stderr)
    return 1 if over else 0


if __name__ == "__main__":
    sys.exit(main())
