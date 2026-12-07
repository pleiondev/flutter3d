# Thousands of units: instancing, not multi-draw indirect

Row F3 of `tasks/1.0-audits/44-features-engines.md` (N2): whether the
renderer draws through `multiDrawIndirect` where a device has it, and
whether "thousands of units" is a setting or a piece of work.

## What the renderer does

It does not draw through `multiDrawIndirect` or `drawIndirect` anywhere.
The hardware contract has both, and `depth_turn.dart` forwards them, but no
node of the frame records one. What it has instead is `InstancedMeshNode`:
one mesh and one material drawn as one instanced call per pass, whatever
the count. A scene of separate `MeshNode`s of the same mesh and material is
not merged into a batch; each visible node is its own draw.

## The measurement

Machine: Apple M3 Pro, Flutter 3.50.2, the wgpu drawing device on Metal
(`WgpuDrawing.open` over `wgpuEngineStages`), a 640 × 360 frame with the
default `RenderSettings`, under `flutter test` (JIT, so the CPU side is
slower than a release build). Cubes 0.4 m on a side on a grid of 100 a
row, one directional light, the camera looking down the field. Five frames
to warm up, then twenty timed from the first `render` to the readback of
the last. 2026-12-07.

| units | drawn as | draw calls | ms a frame |
|---|---|---:|---:|
| 1 000 | separate nodes | 292 | 25.9 |
| 1 000 | one `InstancedMeshNode` | 11 | 7.4 |
| 5 000 | separate nodes | 3 454 | 209.2 |
| 5 000 | one `InstancedMeshNode` | 11 | 8.2 |
| 20 000 | one `InstancedMeshNode` | 11 | 7.3 |

The draw calls of the separate nodes are the ones that survive culling,
once per pass that draws them; the eleven of the instanced runs are the
frame's other passes plus the batch.

## The decision

**Thousands of units are a setting: draw them as an `InstancedMeshNode`.**
Twenty thousand instances cost what a thousand do, under 10 ms a frame here;
the cost of separate nodes is the CPU recording one draw each, which
multi-draw indirect would not remove without the GPU culling and the
per-draw data in buffers that come with it. No row for GPU culling or
multi-draw indirect is opened for 1.0: the number does not ask for one.
A genre that keeps units as nodes (strategy) draws them through a batch
per mesh, as `flutter3d_game_strategy` and the particle system already do.

What is not measured here: a phone, and a batch whose instances move every
frame (the upload of the instance buffer). Both belong to R0.
