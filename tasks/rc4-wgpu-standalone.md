# rc4: wgpu как самостоятельный бэкенд (9ec7caf1)

Решение владельца 09.12.2026: в rc4 `flutter3d_wgpu` становится полноценным бэкендом со своим окном. Сцена целиком на Dart, без Flutter: запуск через `dart run`. Путь «картинка во Flutter» остаётся вторым режимом.

## Что уже есть

- `flutter3d_core`, `flutter3d_hardware`, `flutter3d_shaders`, `flutter3d_cpu`, `flutter3d_sim`, `flutter3d_physics` и `flutter3d_wgpu` не зависят от Flutter. Без Flutter уже собираются рендерер, симуляция и физика.
- `WgpuDrawDevice` (`wgpu_draw_device.dart`, `csrc/f3d_wgpu_draw.c`) рисует в текстуру. Сайдкар (`wgpu_device.dart`, `csrc/f3d_wgpu.c`) считает compute на отдельном устройстве. wgpu-native берётся готовым релизом через хук сборки, sha256 закреплён.
- Без Flutter сейчас нет трёх вещей: окна, поверхности для показа кадра (swapchain) и цикла событий.

## Фазы

1. **Окно и поверхность (macOS первым).** Новый пакет `flutter3d_window` на чистом Dart через FFI.
   - Окно, цикл событий, клавиатура, мышь и геймпад берутся из GLFW. Это C-библиотека, её готовый релиз хук скачивает и проверяет по sha256, так же как wgpu-native.
   - В `f3d_wgpu` добавляется `wgpuInstanceCreateSurface` из нативного хэндла окна: CAMetalLayer, Xlib или Wayland, HWND.
   - `WgpuDrawDevice` рисует кадр в текстуру поверхности и вызывает present.
2. **Цикл и запуск.** `runWindowed(...)` на чистом Dart: рендерер ядра, `EngineLoop` из `flutter3d_sim`, ввод в `InputState`, изменение размера и закрытие окна.
3. **Пример `dart run`.** `packages/flutter3d_window/example`: сцена и небольшое играбельное демо. В зависимостях нет Flutter SDK, а правило структуры проверяет, что `package:flutter` не попадает в граф.
4. **Полное устройство.** Compute и storage-буферы в render-стадиях на одном устройстве с рисованием, multi-draw-indirect, запросы timestamp и occlusion, render bundles. Conformance проходит без declined, кроме того, чего нет в самом wgpu.
5. **Vulkan и D3D12.** Linux (lavapipe и реальный GPU), Windows (WARP и реальный GPU), эталонные кадры на Metal, Vulkan и D3D12 в паритете с Impeller ≤ 0,42 %, ярусы CI зелёные, в SUPPORT для Linux и Windows значится Supported.
6. **Второй режим без копии.** Общий кадр с Flutter через IOSurface, DMA-BUF или DXGI там, где платформа отдаёт текстуру.

## Фаза 4: инвентаризация (09.12.2026)

Прогон до работы: `flutter3d_app/test/wgpu_drawing_conformance_test.dart` на M3 Pro через Metal — 109 прошло, 16 declined. Compute, storage-текстуры в kernels, multi-draw-indirect и timestamp-запросы рисующее устройство заявляло уже с rc.3; SUPPORT.md отставал. Ниже всё, чего устройство не заявляло, против `DeviceFeature` из `flutter3d_hardware` (reserved-фичи не в счёт).

| Фича HAL | В wgpu | Было | Стало (фаза 4) |
|---|---|---|---|
| render-stage-storage | есть (core) | отказ | сделано: секция WebGPU несёт `storage` у стадии, буферы и storage-текстуры в render-стадиях |
| occlusion-query | есть (core) | declined | сделано |
| render-bundles | есть (core) | declined | сделано: бандл пишется теми же `f3d_wgpu_render_*`, count-буфер в бандле — StateError, как в WebGPU |
| indirect-dispatch | есть (core) | declined | сделано |
| indirect-first-instance | есть (`IndirectFirstInstance`) | declined (фичу запрашивали, но не заявляли) | сделано, по адаптеру |
| cube-array-textures | есть (core) | declined | сделано (код уже был, фича не заявлялась) |
| 1d-textures | есть (core) | declined | сделано (то же) |
| mapped-buffers | есть (`mapAsync`) | declined | сделано: staging через копию |
| synchronous-readback | есть (`wgpuDevicePoll` с ожиданием) | declined | сделано |
| sampler-border-color | есть (native `AddressModeClampToBorder`, три цвета — те же, что в HAL) | declined | сделано, по адаптеру |
| pipeline-statistics-query | есть (native), только Vulkan и D3D12, на Metal нет | declined | не сделано: проверить негде до фазы 5 |
| multiview | есть в сборке с `multiview` user define, в релизе wgpu-native нет | declined в обычной сборке | без изменений |
| wireframe | есть (native `PolygonModeLine`) | не заявлена | не сделано, вне списка фазы 4 |
| dual-source-blending | есть (`DualSourceBlending`) | не заявлена | не сделано, вне списка фазы 4 |
| read-write-storage-textures | есть (r32-форматы, core) | не заявлена | не сделано: нужен `storageReadWrite` в ответах о форматах |
| shader-f16, subgroups, clip-distances | есть (фичи адаптера) | не заявлены | не сделано: языковые фичи, нужна проверка бандла в `loadShaders` |
| texture-compression-astc-hdr | есть (native) | не заявлена | не сделано, вне списка фазы 4 |
| gpu-timestamps | есть (timestamp-запросы) | не заявлена | не сделано: нужен поток `gpuTimings` по подписанным проходам |
| separate-stencil-masks | нет (одна пара масок на пайплайн) | declined | отказ остаётся |
| viewport-beyond-target | нет (вьюпорт валидируется внутри цели) | declined | отказ остаётся |
| blend-constant-alpha | нет (нет множителя по альфе константы) | отказ | отказ остаётся |
| shared-textures, shared-buffers, shared-fences | нет в C API wgpu-native (импорта внешней памяти нет) | declined | отказ остаётся |

После: 118 прошло, 7 declined — separate-stencil-masks, viewport-beyond-target, pipeline-statistics-query, multiview (два теста), shared-textures, shared-buffers. Размещение compute: `ComputeExecutors.place` ставит рисующее устройство первым, сайдкар запасным (тест в `drawing_device_test.dart`).

## Порядок

Фазы 1–3 идут первыми: они дают видимый результат, демо в окне на macOS без Flutter. Фаза 4 нужна для «полного» устройства, фазы 5–6 — для платформ.
