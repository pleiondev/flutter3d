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

## Порядок

Фазы 1–3 идут первыми: они дают видимый результат, демо в окне на macOS без Flutter. Фаза 4 нужна для «полного» устройства, фазы 5–6 — для платформ.
