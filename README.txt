SPATIAL COMPOSER V3 - MULTI-CANDIDATE EMBEDDING MVP

Target: Godot 4.8 beta2

Archive contents (copy into project root, preserving paths):
  abstract_level/generation/level_design_spatial_composer_v3.gd
  gameplay/procedural_architectural_level.gd

The procedural pipeline file is a complete replacement. The existing v2
composer, Spatial Demand, Room Composer, LevelDesignModel and Blockout Builder
remain unchanged.

New controls in the ProceduralArchitecturalLevel inspector:
  Spatial Candidate Count: 1..16, default 8
  Spatial Layout Seed: integer, default 0

How it works:
- V3 runs the existing v2 hard-constraint embedding several times, each time
  using a different LevelSpace as the temporary geometric search root.
- It retains only valid candidates, removes exact duplicate layouts and scores
  them by footprint compactness, connector length and perimeter.
- The seed deterministically shuffles candidate roots and selects among the
  best few valid layouts.
- After each temporary reroot, V3 restores the real mission start and its
  player_spawn. The quest start does not move semantically.
- Existing v2 checks still decide whether rooms overlap, whether cycles close,
  whether connector corridors are clear, and whether stair constraints hold.

What this version changes:
- The graph can produce different relative room arrangements when alternative
  rooted embeddings are geometrically valid.
- The result is reproducible for a fixed package, candidate count and seed.
- Logs expose tested/valid/distinct candidates, chosen root and score.

Known limits, stated plainly:
- This is a bounded first V3, not the full planned spatial optimizer.
- It does not yet rotate individual rooms by 90 degrees.
- It does not rewrite topology or infer physical corridors from Quest Locations.
- It does not infer floors or atria from Quest Location names.
- A constrained graph may have only one distinct valid embedding. In that case
  changing the seed cannot manufacture meaningful architectural variation.
- Candidate ranking currently prioritizes compactness and circulation length;
  role-aware adjacency, sightlines and quality-diversity are future work.

Validation status:
- Files were checked for archive integrity with unzip -t.
- Godot was not available in this environment. No Godot parser/runtime test has
  been performed. Run the existing generator scene in the Godot Editor.
