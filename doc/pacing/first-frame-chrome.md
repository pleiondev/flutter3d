# Time to first frame: Chrome

Written by `tool/first_frame.sh` on 2026-10-26 at `97c60aee6`. A cold start in headless Chrome, from the navigation to the first frame of the scene presented, for `flutter3d_app`'s example (its cube) and for a `ModelViewer3D` of a 5.0 MB GLB (32,761 vertices, 64,800 triangles, a 1024 x 1024 PNG), each with the view's warm-up on and off. 7 runs a case, a fresh Chrome profile each, the page served from localhost; milliseconds from the navigation's start, the median and the range. See `tool/first_frame.py` for what each column is read from.

| page | backend | warmUp | first frame | range | flutter | device | glb | decoded | warmed | worst after | fetched MB |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| the example | WebGL2 | on | **724** | 664–1,437 | 438 | 611 | — | — | 716 | 17 | 23.6 |
| the example | WebGL2 | off | **731** | 618–779 | 460 | 631 | — | — | — | 17 | 23.6 |
| the example | WebGPU | on | **598** | 545–753 | 449 | 556 | — | — | 594 | 33 | 23.7 |
| the example | WebGPU | off | **600** | 510–743 | 466 | 566 | — | — | — | 33 | 23.7 |
| ModelViewer3D | WebGL2 | on | **950** | 930–1,008 | 442 | — | 701 | 878 | — | 17 | 24.0 |
| ModelViewer3D | WebGL2 | off | **954** | 908–1,090 | 460 | — | 701 | 882 | — | 17 | 24.0 |
| ModelViewer3D | WebGPU | on | **853** | 791–1,160 | 461 | — | 634 | 815 | — | 17 | 24.2 |
| ModelViewer3D | WebGPU | off | **843** | 774–957 | 445 | — | 610 | 811 | — | 17 | 24.2 |

- browser: Google Chrome 156.0.8078.48, headless, `--use-angle=default` (Metal behind WebGL2 and WebGPU)
- machine: Mac15,6, Apple M3 Pro, macOS 27.2
- Flutter 3.47.0, `flutter build web --release` (dart2js); the WebGL2 rows are the `--dart-define=FLUTTER3D_WEBGPU=false` build, the WebGPU rows the build as it ships
- `main.dart.js` with its parts per build, bytes and gzip -9: cube-webgl 18,755,514 (4,908,684), cube-webgpu 18,906,574 (4,957,182), viewer-webgl 19,242,382 (5,077,934), viewer-webgpu 19,399,768 (5,129,056)
- host load average when the runs began: 40.01, 28.09, 25.27

## Reading it

Written by hand under the generated part, on the same day.

- **The machine was busy.** Other builds ran beside this one (load 25–40
  on eleven cores). An earlier pass the same evening at load 19–30, five
  runs a case, read 100–120 ms lower in every row (the example: 617 and
  566 ms on WebGL2, 473 and 462 ms on WebGPU; the viewer: 827, 831, 745
  and 732 ms), with the same order between rows. The order is the finding;
  a quiet machine's absolute numbers are the next run's to give.
- **Most of the start is not the engine's.** Flutter's own first frame
  (the placeholder) arrives at 440–460 ms; the device opens about 110 ms
  later on WebGPU and 170 ms later on WebGL2, and the cube is on screen
  40 ms (WebGPU) to 100–110 ms (WebGL2) after that.
- **WebGPU starts 100–130 ms sooner than WebGL2**, on both pages.
- **The warm-up costs nothing measurable here, and buys nothing either.**
  The cube has one material and the viewer's first scene has none of its
  own, so there is little to link. In the quieter pass the warm-up made
  the example's first frame 50 ms later on WebGL2 (617 against 566 ms):
  the view starts it from a post-frame callback of the first laid-out
  frame, and in a browser post-frame callbacks run before that frame
  reaches the screen, so its first slice is paid before the first frame
  is seen. In this pass the difference is inside the noise.
- **The 5 MB model** adds 220–255 ms over the cube: its bytes are in at
  610–700 ms from localhost, in the scene 180 ms later, on screen 40–70
  ms after that. Over a real network the download is the number that
  grows.
- **The pages are heavy.** 23.6–24.2 MB of the page's own files reach
  the first frame, served uncompressed: `main.dart.js` alone is 10.9 MB
  (2.5 MB gzipped) and the selected shader bundle 12.6 MB (2.6 MB
  gzipped); the WebGL2 pages load the 8 MB part holding the GLSL table
  as well. The WebGL2-only build still carries the WebGPU WGSL table
  (about 6.4 MB of `main.dart.js`), reached through
  `webGpuMaterialHost()` in `flutter3d_app`'s web runtime shaders, which
  is not behind `FLUTTER3D_WEBGPU`.
