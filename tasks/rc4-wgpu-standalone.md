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

## visionOS: иммерсивное пространство (исследование 09.12.2026)

Задача: сцена на Dart рисует в `ImmersiveSpace` через CompositorServices (`LayerRenderer`, на кадр — drawable с текстурами цвета и глубины и вид на каждый глаз). Flutter-приложение в режиме совместимости iPad такого пространства не откроет, поэтому нужен нативный visionOS-процесс, внутри которого работает Dart. Проверено на Xcode 27.0 (27A266a), SDK XROS27.0 и XRSimulator27.0, симулятор Apple Vision Pro (visionOS 27.0), Flutter 3.50.2, Dart 3.14.2, rustc 1.100.0.

### Что выяснено по трём путям

**(а) Dart AOT как библиотека для xros: нет.**

- У `dart compile exe` и `dart compile aot-snapshot` в `--target-os` есть android, fuchsia, ios, linux, macos, windows; xros/visionos нет.
- Даже `--target-os ios --target-arch arm64` отказывает: `Unsupported target platform ios_arm64. Supported target platforms: linux_arm, linux_arm64, linux_riscv64, linux_x64`. Сам Dart SDK собирает кросс только под Linux, а среды выполнения Dart как библиотеки для мобильных Apple в нём нет.
- `gen_snapshot` для iOS есть только среди артефактов Flutter (`bin/cache/artifacts/engine/ios*/gen_snapshot_arm64`), и его снимок исполняет только движок Flutter. Значит, Dart в нативном visionOS-процессе есть только через путь (б).

**(б) Встроенный FlutterEngine без FlutterViewController: работает в симуляторе, с переписанной платформой Mach-O.**

- В `Flutter.xcframework` есть срезы `ios-arm64` и `ios-arm64_x86_64-simulator`, xros нет.
- Компоновщик не берёт iOS-объекты в visionOS-сборку: `ld: building for 'visionOS-simulator', but linking in dylib (...) built for 'iOS-simulator'`. dyld отказывает и при `dlopen`: `incompatible platform (have 'iOS-simulator', need 'visionOS-simulator')`.
- Если переписать `LC_BUILD_VERSION` (`vtool -set-build-version visionossim 2.0 27.0 -replace` на arm64-срезе, затем `codesign -fs -`), библиотека загружается: проба на C в `xcrun simctl spawn` вернула 42, а у `Flutter.framework` из среза симулятора находится класс `FlutterEngine`.
- В прототипе (ниже) `FlutterEngine` создаётся через `init` и `run`, без вида и без `FlutterViewController`, и исполняет `main` из Dart (debug, JIT, `kernel_blob.bin`). Dart через `@Native` вызывает экспортированные из Swift символы `@_cdecl`. В логе симулятора есть `flutter: f3d: dart scene running`, а цвет фона на скриншоте задан из Dart.
- Для устройства та же перезапись нужна срезу `ios-release` (`ios-arm64` на платформу `visionos`). `App.framework` проще: `gen_snapshot --snapshot_kind=app-aot-assembly` даёт ассемблер, и его собирает `clang -target arm64-apple-xros` сразу как родной visionOS-код, без перезаписи. На устройстве не проверено: устройства нет, а симулятор исполняет только debug.
- Риски: это не поддерживаемая сборка Flutter, поэтому обновление движка может сломать её без предупреждения. Движок вызывает API iOS, которых нет в SDK visionOS (например, `UIScreen`). В среде выполнения они есть, ведь на них работают приложения в режиме совместимости, но поведение в иммерсивной сцене не гарантировано. Как к перезаписанному бинарнику отнесётся App Store review, неизвестно.

**(в) wgpu-native под visionOS: собран стабильным Rust, кадр wgpu в drawable работает в симуляторе.**

- В rustc 1.100.0 stable `aarch64-apple-visionos` и `aarch64-apple-visionos-sim` есть в `rustup target list` с готовым rust-std, без nightly и `-Zbuild-std`.
- wgpu-hal 29.0.3 включает Metal по `target_vendor = "apple"` и знает visionOS (`OsType::VisionOs`).
- Правки исходника v29.0.1.1 лежат рядом с правками multiview, в `packages/flutter3d_wgpu/tool/hook/wgpu_native_visionos.dart` (`wgpuVisionOsEdits`, каждая с числом вхождений: текст, найденный не столько раз, останавливает сборку). Что они меняют: `target_os = "visionos"` дописан в условие Metal-функций (`wgpuDeviceGetNativeMetalDevice`, `wgpuTextureGetNativeMetalTexture`, источник CAMetalLayer; 7 мест в `lib.rs`, 2 в `conv.rs`), `hal/renderdoc` выключен для visionos так же, как для ios и macos, и добавлена функция C API `wgpuDeviceCreateTextureFromMetalF3D(device, id<MTLTexture>, const WGPUTextureDescriptor *)` поверх `wgpu_hal::metal::Device::texture_from_raw` и `Global::create_texture_from_hal`. Ей нужны прямые зависимости `objc2` и `objc2-metal` (версии, которые wgpu-hal уже закрепил в `Cargo.lock`).
- Сборку делает `packages/flutter3d_wgpu/tool/build_wgpu_native_visionos.dart <каталог> [цели]`: исходник по sha256 из `wgpu_native_multiview.dart`, правки multiview, затем правки visionOS, `cargo build --release --lib`, bindgen направлен на SDK через `xcrun` (`wgpuNativeVisionOsEnvironment`). Цели `visionos-aarch64` и `visionos-aarch64-simulator` добавлены в `wgpuNativeTriple`. Хук сам их не собирает: в code assets нет ОС visionOS.
- `aarch64-apple-visionos-sim` собран 09.12.2026 через `lo` за ~35 минут (холодный кэш, пониженный приоритет); `libwgpu_native.a` экспортирует `wgpuDeviceCreateTextureFromMetalF3D`. `aarch64-apple-visionos` (устройство) собран следом за ~11 минут, с тем же экспортом; на устройстве не запускался.
- В `csrc/` новый раздел ABI 10, `f3d_wgpu_external.c`: `f3d_wgpu_image_from_metal` оборачивает чужую `MTLTexture` в `F3dWgpuImage` (только при `F3D_WGPU_EXTERNAL_METAL`, то есть над этой сборкой; иначе отказ с причиной), а `F3dWgpuTarget` (`f3d_wgpu_target_create`, `_draw`, `_release`) рисует кадр в слой цели так же, как поверхность рисует его в окно: полноэкранный треугольник (шейдер общий с `f3d_wgpu_surface.c`), глубина цели очищается до заданного значения. `wgpuAbiVersion` в Dart поднят до 10, хук компилирует новый файл.
- Стерео: на устройстве раскладка `layered`, одна текстура-массив со слоем на глаз. `f3d_wgpu_target_draw` рисует в слой `sliceIndex`; проход на два вида сразу (маска `0b11`, `WGPUMultiviewF3D`) прямо в обёрнутую текстуру ещё не проверен. Фовеацию (rasterization rate map) wgpu не применит, её надо выключить.

**(г) Ещё путь: Mac рисует для Vision Pro.** В SDK macOS 27 есть `CompositorServices.framework` (в заголовках `macosx(26.0)`) и SwiftUI `RemoteImmersiveSpace`: процесс на Mac рисует иммерсивное пространство подключённого Vision Pro. Тогда Dart работает на macOS как есть (`dart run`, `flutter3d_window`, выпущенный wgpu-native для macOS), без перезаписанного движка. Без гарнитуры не проверить, и это не автономное приложение.

### Прототип: `examples/visionos_immersive/`

- `project.yml` (xcodegen) и `Sources/`: SwiftUI-приложение, которое сразу открывается в полном `ImmersiveSpace` (роль сцены по умолчанию `CPSceneSessionRoleImmersiveSpaceApplication`). В нём `CompositorLayer` и цикл кадров на отдельном потоке: `queryNextFrame`, `predictTiming`, `queryDrawable`, якорь устройства из ARKit `WorldTrackingProvider`, проекция `computeProjection(viewIndex:)`, reverse-Z, `encodePresent`.
- Рисует wgpu, Metal-заглушки больше нет. `csrc/` из `flutter3d_wgpu` компилируется прямо в приложение (`F3D_WGPU_MULTIVIEW`, `F3D_WGPU_EXTERNAL_METAL`) и линкуется с `libwgpu_native.a` для своей SDK. На каждый вид Swift рисует куб через рисующую половину `f3d_wgpu` (модуль WGSL, конвейер и проход словами, uniform с матрицей) в собственные цвет (rgba8unorm) и глубину, затем `f3d_wgpu_target_draw` переносит кадр в слой drawable (bgra8Unorm_srgb), обёрнутый `f3d_wgpu_image_from_metal` на этот кадр, и очищает глубину компоновщика до дальней плоскости. wgpu отправляет работу в свою очередь, поэтому перед `encodePresent` стоит `f3d_wgpu_finish`.
- `dart/lib/main.dart`, как и раньше: сцена на Dart без `package:flutter` задаёт цвет фона и скорость вращения через `f3d_immersive_set_clear` и `f3d_immersive_set_spin`.
- `prepare.sh` складывает в `vendor/` (не в git) перезаписанный `Flutter.framework`, `App.framework` с `flutter_assets` и wgpu-native (симулятор; с `F3D_DEVICE=1` и устройство). Сборка wgpu-native кэшируется между запусками.
- Запуск: `./prepare.sh`, `xcodegen generate`, `lo xcodebuild -project VisionImmersive.xcodeproj -scheme VisionImmersive -sdk xrsimulator build`, `xcrun simctl install` и `launch`.
- Проверено 09.12.2026 в симуляторе Apple Vision Pro (visionOS 27.0): в консоли `f3d_wgpu ABI 10`, `wgpu adapter Apple xrOS simulator GPU, backend 3` (Metal), раскладка `layered` (raw 2), один вид 3840×2160×1, `dart scene running`; ошибок обёртки и переноса нет. На скриншоте вращающийся куб wgpu на зелёном фоне, заданном из Dart. Местами у ребра куба видны полосы: вероятно, перепроекция компоновщика по глубине, очищенной до дальней плоскости. Глубину кадра стоит переносить в глубину компоновщика.

### Что дальше, по порядку

1. Сцену рисует `WgpuDrawDevice` из Dart, а не куб в Swift: Swift на каждом кадре передаёт в Dart обёрнутые изображения и матрицы видов (FFI-колбэк или общая очередь), Dart рисует сцену движка в них; `f3d_wgpu_*` уже в процессе, связать их с `@Native` без хука.
2. Глубина кадра в глубину компоновщика (тот же перенос с записью глубины) и проход multiview с маской `0b11` прямо в обёрнутый массив на устройстве.
3. Release на устройстве: перезапись `ios-release` `Flutter.framework`, AOT `App.framework` под xros, wgpu-native `visionos-aarch64`. Проверить на Vision Pro, затем решить, поддерживаем ли путь (б) или переходим на (г).
