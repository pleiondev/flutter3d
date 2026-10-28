# wgpu

wgpu is the fifth backend, new in rc.3. It is wgpu-native, a WebGPU that
runs outside the browser on Vulkan, Direct3D 12 or Metal, and it draws the
same WGSL that the browser's WebGPU backend draws. On Linux and Windows,
where Flutter GPU is off or still young, it is what puts the engine on the
GPU instead of the software rasteriser. This page reads whatever device is
open, like the other backend pages, so on the app you are looking at it may
well be something else.

## Step 1: Where it sits in the order

`platformDevices()` is the registry an app gets when it names no device. On
Linux and Windows it tries Impeller first, then wgpu, then the software
rasteriser. The frame is read back and shown by copy, so a desktop runner
needs no native code for it.

{{code order}}

> **Note.** The engine's golden pictures have a wgpu pass of their own, so a
> frame drawn through wgpu is checked against the same pictures as the other
> four backends.

## Step 2: Why this device and not another

When a device is not the first one a registry tried, `openDevice` prints
one line saying what it chose and what it passed over, and why. The same
answer stays on the device as `BackendChoice.of(device)`, so a diagnostics
panel or a bug report can read it as values instead of parsing the log.

{{code choice}}

## Step 3: On other platforms

On macOS, iOS and Android, Impeller stays the GPU backend and wgpu is not
in the default registry. A registry of your own can add it, and a headset
can ask for it by multiview.

{{code elsewhere}}

## Step 4: Read the device in front of you

The panel shows the order this platform tries and the reason the open
device won, read live from the app you are running.

{{code choice}}
