# Time to first frame: Chrome

Written by `tool/first_frame.sh` on 2026-10-27 at `8cad06d77`. A cold start in headless Chrome, from the navigation to the first frame of the scene presented, for `flutter3d_app`'s example (its cube) and for a `ModelViewer3D` of a 5.0 MB GLB (32,761 vertices, 64,800 triangles, a 1024 x 1024 PNG), each with the view's warm-up on and off. 7 runs a case, a fresh Chrome profile each, the page served from localhost; milliseconds from the navigation's start, the median and the range. See `tool/first_frame.py` for what each column is read from.

| page | backend | warmUp | first frame | range | flutter | device | glb | decoded | warmed | worst after | fetched MB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| the example | WebGL2 | on | **532** | 525–547 | 298 | 444 | — | — | 544 | 17 | 7.7 |
| the example | WebGL2 | off | **536** | 528–587 | 298 | 448 | — | — | — | 17 | 7.7 |
| the example | WebGPU | on | **423** | 402–434 | 304 | 396 | — | — | 490 | 67 | 6.8 |
| the example | WebGPU | off | **417** | 403–424 | 298 | 390 | — | — | — | 50 | 6.8 |
| ModelViewer3D | WebGL2 | on | **798** | 784–864 | 315 | — | 551 | 737 | — | 17 | 8.2 |
| ModelViewer3D | WebGL2 | off | **792** | 766–802 | 325 | — | 553 | 726 | — | 17 | 8.2 |
| ModelViewer3D | WebGPU | on | **692** | 677–697 | 317 | — | 481 | 650 | — | 17 | 7.2 |
| ModelViewer3D | WebGPU | off | **679** | 674–702 | 316 | — | 468 | 641 | — | 17 | 7.2 |

- browser: Google Chrome 156.0.8078.48, headless, `--use-angle=default` (Metal behind WebGL2 and WebGPU)
- machine: Mac15,6, Apple M3 Pro, macOS 27.2
- Flutter 3.47.0, `flutter build web --release` (dart2js); the WebGL2 rows are the `--dart-define=FLUTTER3D_WEBGPU=false` build, the WebGPU rows the build as it ships
- `main.dart.js` with its parts per build, bytes and gzip -9: cube-webgl 12,509,581 (3,763,888), cube-webgpu 19,214,903 (5,042,568), viewer-webgl 12,997,865 (3,933,498), viewer-webgpu 19,709,215 (5,214,730)
- host load average when the runs began: 4.65, 4.06, 3.96

## Reading it

Written by hand under the generated part, on the same day.

- **A quiet machine this time.** The load average was about 4 when the
  runs began, against 15–23 for the morning's pass at `164990ed7`, and
  every row's range is under 100 ms wide where that pass's were 250–1,000.
  Flutter's own first frame (the `flutter` column) reads 298–325 ms, so
  these are the numbers to compare against, not the morning's.
- **A page fetches a third of what it did.** 6.8–8.2 MB against 17.0–24.2
  in the morning: the WebGPU page no longer carries the WGSL table in
  `main.dart.js` beside the shader bundle, and each backend fetches only
  its own section's bundle. The `main.dart.js` sizes above count the
  deferred parts, which the page does not fetch.
- **WebGPU starts sooner than WebGL2** on both pages: the example's first
  frame at 423 ms against 532 with the warm-up on, the viewer's at 692
  against 798.
- **The warm-up comes after the first frame and costs it nothing.** Its
  end (`warmed`) is 544 ms against a first frame at 532 on WebGL2, and 490
  against 423 on WebGPU. With it on or off the first frame moves by 4–13
  ms, inside each row's range.
