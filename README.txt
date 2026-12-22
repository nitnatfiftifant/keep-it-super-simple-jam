Spatial Composer v2 - local replacement

Files:
- abstract_level/generation/level_design_spatial_composer.gd
  Replace the existing file at the same project path.
- tests/fixtures/spatial_composition_demo_level_design.json
  Copy into res://tests/fixtures/.

To inspect the larger example:
1. Replace the composer script.
2. Copy the fixture into the project.
3. Select the ProceduralArchitecturalLevel node and set its inherited
   design_path to:
   res://tests/fixtures/spatial_composition_demo_level_design.json
4. Keep generate_on_ready enabled and run the scene with F6/F5 as appropriate.

The fixture contains 11 spaces, 14 transitions, a ground-floor network with
multiple loops, and an upper gallery/overlook connected by a stair. It is a
stress/demo fixture, not a hand-authored finished level.

Important:
- The composer uses bounded backtracking to place rooms without same-floor
  rectangle intersections and requires every horizontal edge to become a
  real shared-wall opening. Cycles are constraints and are retained.
- It can report that no embedding was found. That is preferable to silently
  dropping transitions or producing knowingly invalid geometry.
- The search uses a finite set of tangent offsets. This is a practical first
  solver, not a complete orthogonal graph-embedding algorithm.
- Godot was not available in the build environment. The script and fixture
  were not executed in the Godot editor. Validate them there before relying on
  the generated blockout.
