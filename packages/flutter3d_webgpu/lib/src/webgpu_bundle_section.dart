/// The WebGPU section of a `ShaderBundle`: WGSL sources and their reflection.
///
/// **One model, in `flutter3d_shaders`, since 1.0.0-rc.3.** The reader that
/// lived here and the one the native wgpu device kept were the same
/// document twice, with a bridge in `flutter3d_app` copying one into the
/// other; both devices now read `flutter3d_shaders`' model, beside the
/// writer (`wgslSectionDocument`). This file hands it on to this package's
/// own libraries under the names they always imported.
library;

export 'package:flutter3d_shaders/translate.dart'
    show
        WebGpuAttribute,
        WebGpuBlock,
        WebGpuBlockMember,
        WebGpuSampler,
        WebGpuSectionStages,
        WebGpuStage,
        WebGpuTextureDimension,
        decodeWebGpuSection,
        encodeWebGpuSection,
        webGpuEntryPoint,
        webGpuSectionVersion,
        webGpuStagesOf;
