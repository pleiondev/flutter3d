# Time to first frame: Chrome

Written by `tool/first_frame.sh` on 2026-10-27 at `164990ed7`. A cold start in headless Chrome, from the navigation to the first frame of the scene presented, for `flutter3d_app`'s example (its cube) and for a `ModelViewer3D` of a 5.0 MB GLB (32,761 vertices, 64,800 triangles, a 1024 x 1024 PNG), each with the view's warm-up on and off. 7 runs a case, a fresh Chrome profile each, the page served from localhost; milliseconds from the navigation's start, the median and the range. See `tool/first_frame.py` for what each column is read from.

| page | backend | warmUp | first frame | range | flutter | device | glb | decoded | warmed | worst after | fetched MB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| the example | WebGL2 | on | **918** | 700–1,182 | 471 | 653 | — | — | 942 | 17 | 17.0 |
| the example | WebGL2 | off | **852** | 711–1,271 | 486 | 677 | — | — | — | 17 | 17.0 |
| the example | WebGPU | on | **952** | 602–1,119 | 786 | 918 | — | — | 961 | 67 | 23.7 |
| the example | WebGPU | off | **914** | 580–966 | 630 | 868 | — | — | — | 50 | 23.7 |
| ModelViewer3D | WebGL2 | on | **1,606** | 946–1,912 | 912 | — | 1,272 | 1,516 | — | 17 | 17.5 |
| ModelViewer3D | WebGL2 | off | **1,169** | 921–2,199 | 514 | — | 886 | 1,088 | — | 17 | 17.5 |
| ModelViewer3D | WebGPU | on | **1,047** | 895–1,391 | 637 | — | 820 | 1,016 | — | 17 | 24.2 |
| ModelViewer3D | WebGPU | off | **908** | 834–1,354 | 518 | — | 682 | 868 | — | 17 | 24.2 |

- browser: Google Chrome 156.0.8078.48, headless, `--use-angle=default` (Metal behind WebGL2 and WebGPU)
- machine: Mac15,6, Apple M3 Pro, macOS 27.2
- Flutter 3.47.0, `flutter build web --release` (dart2js); the WebGL2 rows are the `--dart-define=FLUTTER3D_WEBGPU=false` build, the WebGPU rows the build as it ships
- `main.dart.js` with its parts per build, bytes and gzip -9: cube-webgl 12,212,679 (3,681,901), cube-webgpu 18,917,057 (4,960,271), viewer-webgl 12,700,936 (3,851,503), viewer-webgpu 19,411,352 (5,132,587)
- host load average when the runs began: 14.98, 20.24, 23.39

## Reading it

Written by hand under the generated part, on the same day.

- **The warm-up now starts after the first frame is on screen.** Until
  `5653c24d4` the view started it from a post-frame callback of the first
  laid-out frame, which in a browser runs before that frame is
  composited, so its first slice was paid before the first frame was seen:
  on 2026-10-26 the example's warm-up had finished (716 ms on WebGL2, 594
  on WebGPU) before its first frame was presented (724 and 598). On the
  web it now waits for the frame that drew the scene to finish and the
  next to begin. The `warmed` column shows it: 942 ms against a first
  frame at 918 on WebGL2, 961 against 952 on WebGPU (medians), so the
  warm-up's work comes after the first frame rather than before it.
- **The absolute numbers are a busy machine's.** Other builds ran beside
  this one; the load average was 15–23 when the runs began and 70 when
  they ended. Flutter's own first frame, which nothing here touches, read
  470–910 ms against 440–460 the day before, and the range of every row
  is 250–1,000 ms wide. The on-off differences in this pass (the example
  66 and 38 ms slower with the warm-up, the viewer 440 and 140 ms) follow
  the `flutter` column, which differs as much between the same rows, and
  are noise; a quiet machine's rerun is the one to read them from.
- **WebGPU still starts sooner than WebGL2** on the viewer page (908
  against 1,169 ms with the warm-up off); on the cube page the load hid
  the difference.
- **The WebGL2 pages are lighter**: 17.0–17.5 MB fetched against 23.6–24.0
  the day before, and `main.dart.js` 3.7 MB gzipped against 4.9 MB, since
  a WebGL2-only build no longer carries the WebGPU WGSL table. The
  WebGPU pages are unchanged at 23.7–24.2 MB, the selected shader bundle
  (12.6 MB, 2.6 MB gzipped) the largest file after the script.
