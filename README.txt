Spatial Composition refactor - stage 1

Target: Godot 4.8 beta2 project.

Install from the project root:
1. Copy abstract_level/generation/spatial_composition/spatial_composition_embedding.gd and overwrite the existing file.
2. Add abstract_level/generation/spatial_composition/spatial_composition_graph_embedding.gd at the same relative path.

The public API of SpatialCompositionEmbedding is preserved. assign_floors(), build_vertical_groups(), initial_positions(), group_members(), and unique_values() remain available.

What changes:
- Horizontal graph placement is now initialized globally over vertical-space groups.
- Every horizontal transition contributes a spring, including cycle-closing edges and alternate routes.
- The initial arrangement uses deterministic seed-driven structural strategies rather than a BFS parent/child fan snapped to 90-degree directions.
- A global iterative solve balances graph-edge lengths and room-envelope separation.
- Vertically connected spaces retain a shared X/Z position; collision forces are only applied between groups that share at least one floor.

Compatibility boundary:
- This stage intentionally preserves axis-aligned room envelopes and the existing cardinal portal contract. V3/V4 consumers still require cardinal room sides. It does not yet rotate room polygons or change the V4 connector contract.
- Existing V3 relaxation, portal selection, collision resolution, and V4 physical route validation remain in place.
- V4 still invokes V3 once per seed with candidate_count=1. Seed variation now changes the global initialization, but cross-seed geometry fingerprints and candidate-pool deduplication are not added in this stage.

Validation:
- Archive integrity checked with unzip -t.
- Godot is not installed in the execution environment, so this code has not been parsed or run by the Godot editor. Do not treat it as engine-verified.
