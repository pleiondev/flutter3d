/// The pages of the `formats` category.
///
/// **One file a category, and only this category's worker writes it**, so the
/// pages of nine categories can be written at once without meeting in a shared
/// list. `lib/src/catalog/catalog.dart` joins them.
library;

import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The `formats` category's pages, the files the engine reads, writes and converts, in the order the tree
/// lists them; `kCatalog` joins this list with the other twelve.
const List<Feature> formatsFeatures = <Feature>[
  Feature(
    id: 'gltf-load',
    title: 'glTF and GLB',
    category: Category.formats,
    summary:
        'The format most tools export to, read down to meshes and '
        'materials this engine can draw.',
    since: '0.1.0',
    evidence:
        'glTF 2.0 / GLB and Wavefront OBJ behind one document abstraction, '
        'plus `.f3d`, the engine\'s own container',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/gltf/gltf_loader.dart',
      'packages/flutter3d_core/lib/src/formats/gltf/gltf_asset.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'Every object keeps its glTF extension blocks and the writer writes them back, and a GltfExtensionReader reads a vendor\'s own; the page round-trips one.',
        evidence: 'A plugin reads a glTF extension of its own.',
      ),
    ],
  ),
  Feature(
    id: 'gltf-cameras-lights',
    title: 'Cameras and lights from a file',
    category: Category.formats,
    summary:
        'A camera and a punctual light, held on a document the same way a '
        'mesh is, written into a GLB and read back.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        'lights through `KHR_lights_punctual`, cameras, `extras` on five '
        'kinds of object',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/model_camera.dart',
      'packages/flutter3d_core/lib/src/formats/model_light.dart',
    ],
  ),
  Feature(
    id: 'gltf-write',
    title: 'Writing GLB',
    category: Category.formats,
    summary:
        'Any decoded document, written out as a self-contained GLB, '
        'optionally quantized and reordered for a smaller file.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`GltfWriter` writes a self-contained GLB: geometry, materials and '
        'samplers, skins, animation channels in all three interpolations, '
        'morph targets with their names, lights through '
        '`KHR_lights_punctual`, cameras, `extras` on five kinds of object',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/gltf/gltf_writer.dart',
    ],
  ),
  Feature(
    id: 'variants-and-pointers',
    title: 'Variants and animation pointers',
    category: Category.formats,
    summary:
        'One model that changes its look by name, and a clip that '
        'animates a material and a light rather than a node.',
    since: '0.8.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence: 'Variants and animation pointers.',
    keywords: <String>['KHR_materials_variants', 'KHR_animation_pointer'],
    packages: <String>['flutter3d', 'flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/animation/animation_pointer.dart',
      'packages/flutter3d_core/lib/src/engine/assets/pointer_targets.dart',
      'packages/flutter3d/lib/src/engine/assets/model_instance.dart',
    ],
  ),
  Feature(
    id: 'export-validate',
    title: 'Export, read back, compare',
    category: Category.formats,
    summary:
        'Write a document, read the file back, and report what a real '
        'round trip changed or could not carry.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`exportToGlb`, `exportToObj`, `exportToStl` and `exportToF3d` '
        'answer an `ExportReport` with the files, the warnings and the '
        'differences `compareModelDocuments` found on reading the file '
        'back, morph targets included. `validateGltfExport` checks each '
        "accessor's declared bounds against its data",
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/export_report.dart',
      'packages/flutter3d_core/lib/src/formats/document_compare.dart',
      'packages/flutter3d_core/lib/src/formats/gltf/gltf_validate.dart',
    ],
  ),
  Feature(
    id: 'obj',
    title: 'OBJ and MTL',
    category: Category.formats,
    summary:
        'Plain-text geometry, older than glTF, with normals filled in '
        'when the file leaves them out.',
    since: '0.1.0',
    evidence:
        'glTF 2.0 / GLB and Wavefront OBJ behind one document abstraction, '
        'plus `.f3d`, the engine\'s own container',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/obj/obj_loader.dart',
      'packages/flutter3d_core/lib/src/formats/obj/obj_writer.dart',
    ],
  ),
  Feature(
    id: 'stl',
    title: 'STL',
    category: Category.formats,
    summary:
        'A flat triangle soup with no shared vertices, told apart from '
        'ASCII by the file\'s own size arithmetic.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`StlLoader` reads both dialects and tells them apart by the '
        "file's size arithmetic, since a binary header often begins with "
        '`solid`',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/stl/stl_loader.dart',
      'packages/flutter3d_core/lib/src/formats/stl/stl_writer.dart',
    ],
  ),
  Feature(
    id: 'usdz',
    title: 'USDZ export',
    category: Category.formats,
    summary:
        'Geometry written into the ZIP archive Quick Look opens, one '
        'Mesh prim a surface, no materials yet.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`UsdzWriter` writes geometry only, one `Mesh` prim per surface, '
        'in an archive macOS identifies as USDZ',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/usdz/usdz_writer.dart',
      'packages/flutter3d_core/lib/src/formats/usdz/usdz_zip.dart',
    ],
  ),
  Feature(
    id: 'f3d',
    title: 'The .f3d container',
    category: Category.formats,
    summary:
        "The engine's own container, converted offline so loading it is "
        'almost no work at all.',
    since: '0.1.0',
    evidence:
        'glTF 2.0 / GLB and Wavefront OBJ behind one document abstraction, '
        'plus `.f3d`, the engine\'s own container',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/f3d/f3d_loader.dart',
      'packages/flutter3d_core/lib/src/formats/f3d/f3d_writer.dart',
      'packages/flutter3d_core/lib/src/formats/f3d/f3d_format.dart',
    ],
  ),
  Feature(
    id: 'ktx2',
    title: 'KTX2 and Basis textures',
    category: Category.formats,
    summary:
        'A compressed-texture container, including Basis Universal '
        'files transcoded to plain RGBA8 at load time.',
    since: '0.4.2',
    evidence: 'KTX2 is read.',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/ktx2/ktx2_loader.dart',
      'packages/flutter3d_core/lib/src/formats/ktx2/basis_universal/etc1s_transcoder.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A texture says whether it is sRGB or linear, read off the KTX2 file\'s descriptor, and is decoded once; the page assigns the file\'s colour space.',
        evidence: 'A texture says whether it is linear.',
      ),
    ],
  ),
  Feature(
    id: 'texture-compression',
    title: 'Compressing a texture',
    category: Category.formats,
    summary:
        'Four block encoders, a mip chain, and a KTX2 container to write '
        'the result into.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`encodeBc1`, `encodeBc3`, `encodeEtc2Rgb8` and `encodeAstc4x4` '
        'encode, `buildMipChain` halves with a box filter, and `writeKtx2` '
        'writes the container',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/ktx2/encode/bc1_encoder.dart',
      'packages/flutter3d_core/lib/src/formats/ktx2/encode/mip_chain.dart',
      'packages/flutter3d_core/lib/src/formats/ktx2/encode/ktx2_writer.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'The engine writes Basis Universal UASTC itself, with the descriptor a KTX2 reader needs; the page writes a UASTC file and reads it back.',
        evidence: 'A Basis Universal encoder.',
      ),
    ],
  ),
  Feature(
    id: 'draco',
    title: 'Draco meshes',
    category: Category.formats,
    summary:
        'A compressed mesh format read all the way, both connectivity '
        'methods and every prediction scheme a current encoder writes.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`decodeDraco` now reads edgebreaker connectivity, which is what '
        'every encoder writes unless told otherwise',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/draco/draco_decoder.dart',
    ],
  ),
  Feature(
    id: 'meshopt',
    title: 'Meshopt compression',
    category: Category.formats,
    summary:
        "A mesh's vertex and index buffers, packed by "
        '`EXT_meshopt_compression` and decoded again on the way back in.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence: '`EXT_meshopt_compression`, which the reader decodes too',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/meshopt/meshopt_vertex_codec.dart',
      'packages/flutter3d_core/lib/src/formats/meshopt/meshopt_index_codec.dart',
      'packages/flutter3d_core/lib/src/formats/gltf/gltf_writer.dart',
    ],
  ),
  Feature(
    id: 'image-decode',
    title: 'Image decoding without dart:ui',
    category: Category.formats,
    summary:
        'PNG, JPEG and Radiance .hdr, each read by a decoder that needs '
        'no window and no Flutter binding.',
    since: '0.7.0',
    evidence: 'PNG and JPEG decoders that need no `dart:ui`',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/image/png_decoder.dart',
      'packages/flutter3d_core/lib/src/formats/image/jpeg_decoder.dart',
      'packages/flutter3d_core/lib/src/formats/image/hdr_decoder.dart',
    ],
  ),
  Feature(
    id: 'custom-decoder',
    title: 'A decoder of your own',
    category: Category.formats,
    summary:
        "A studio's own format, read through the same plugin boundary a "
        'built-in reader goes through.',
    since: '0.5.0',
    approximate: true,
    evidence: 'no explicit origin',
    keywords: <String>['ModelLoadRequest'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/model_loader.dart',
    ],
  ),
  Feature(
    id: 'model-asset',
    title: 'Loading into a scene',
    category: Category.formats,
    summary:
        'A decoded document uploaded once and placed as many times as a '
        'scene wants, whatever format it came from.',
    since: '0.4.0',
    approximate: true,
    evidence: 'no explicit origin',
    keywords: <String>['ModelAsset'],
    engineFiles: <String>[
      'packages/flutter3d/lib/src/engine/assets/model_asset.dart',
      'packages/flutter3d/lib/src/engine/assets/model_instance.dart',
    ],
  ),
  Feature(
    id: 'texture-transform',
    title: 'Texture transform',
    category: Category.formats,
    summary:
        "A material's texture coordinates, scaled, rotated or moved "
        'without touching the texture itself.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    evidence:
        '`withTextureTransform` gives a mesh with that transform applied '
        'to its texture coordinates, tangents turned and mirrored with '
        'them',
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/texture_transform_bake.dart',
    ],
  ),
  Feature(
    id: 'build-convert',
    title: 'The build-time converter',
    category: Category.formats,
    summary:
        'The command line tool that turns a glTF, OBJ or STL model into '
        'this engine\'s own .f3d container ahead of time.',
    since: '0.7.0',
    evidenceFile: 'packages/flutter3d_build/CHANGELOG.md',
    evidence:
        "Converts a glTF, GLB, OBJ or STL model into the engine's `.f3d` "
        'container, and a directory converts every recognised model under '
        'it',
    packages: <String>['flutter3d_build'],
    engineFiles: <String>[
      'packages/flutter3d_build/bin/convert.dart',
      'packages/flutter3d_build/bin/init.dart',
    ],
  ),
];
