# Semantic Spatial Fields v0.2.1 — Workbench UI hotfix

This is a focused hotfix on top of `semantic_spatial_fields_v0_2.zip`.

## Replaced / added files

- `workbench/spatial_composition_preview.gd`
  - Defers the `TabContainer.set_tab_title()` operation until the next process frame.
  - Checks that the preview is still attached and that its tab index is valid before setting the title.
  - This addresses the race where the dynamically added sixth child enters `_ready()` before the TabContainer's internal TabBar has registered it.
- `workbench/topology_graph_view.gd`
  - Allows the graph to scale below 1.0 when its topology is larger than the canvas.
  - Clamps available canvas dimensions to positive values and keeps a small lower scale bound.

## Install

Extract over the project root and replace files, preserving paths. The archive intentionally contains the full v0.2 package plus these fixes so it can be installed as one replacement package.

## Test status

The GDScript has not been run in Godot in this environment. Verify the Workbench with F5. The semantic generator test failure is not masked or weakened by this hotfix: its exact failing assertion still needs to be identified from the error line printed immediately before `SPATIAL SEMANTIC FIELD GENERATOR TEST FAILED`.
