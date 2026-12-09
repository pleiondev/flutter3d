# flutter3d_model_core

The headless half of [flutter3d](https://flutter3d.pleion.dev)'s model editor:
the project being edited, the commands that change it, the history that takes
them back, and the rules about whether the result can leave.

Plain Dart, with no Flutter, no renderer and no disk. This is the same split
`flutter3d_editor_core` made for levels, for the same reason: the programs that
most want to check a document are the ones with no window in them.

## What is here

The whole headless editor, about 27,000 lines of Dart under `lib/`:

- `ModelProject` and its objects: parametric shapes, meshes with topology,
  the shared material table, images, lights, the rig, clips and shape keys.
- `ModelCommand`, the class every edit is one of (objects, meshes, selection,
  materials and texture graphs, modifiers, UVs, sculpting and painting, the
  rig and its weights, keys and clips, LODs, bakes), and `modelCommandNames`,
  which `flutter3d_mcp`'s model server offers one tool each.
- `ModelHistory`, the undo stack an agent and a person share, with who made
  each step, and the command journal a session can be recovered from.
- The `.f3dproj` project format, its reader and writer, and its fixtures.
- `ExportReadiness` and the exporters' checks, and the renderer's view of a
  project: `renderProject`, render sheets and snapshots, drawn on whatever
  device a caller hands it, `flutter3d_cpu`'s included.

The package was registered before it was filled, so the structure scan, the
publishing order and the container check have covered it since its first
commit. The design it was built to is in `doc/model-editor-plan.md` §2.2.

## Licence

MIT.
