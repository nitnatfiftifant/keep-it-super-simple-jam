Level Design Blockout geometry audit update

Files to replace/add:
- Replace gameplay/level_design_blockout_builder.gd
- Replace tests/level_design_blockout_geometry_regression_test.gd
- Add tests/level_design_blockout_geometry_regression_test.tscn

Run in Godot Editor:
1. Open the project in Godot 4.8 beta2.
2. Open tests/level_design_blockout_geometry_regression_test.tscn.
3. Run the scene with F6.
4. Check the Output panel for BLOCKOUT GEOMETRY TRACE and the final regression result.
5. Then run the existing tests/level_design_blockout_regression_test.tscn with F6.

What changed:
- Wall input ranges retain their originating space/side and world-space interval.
- Merged wall segments retain only the source contributions that actually overlap that segment. The old implementation attached every source on the same infinite wall line to every resulting segment, which made diagnostics misleading.
- The builder retains world-space opening intervals for every geometric wall line.
- The geometry audit now checks actual child CollisionShape3D and MeshInstance3D nodes, BoxShape3D/BoxMesh dimensions, local transforms, wall dimensions, contribution coverage, and intersections between generated wall segments and registered door openings.
- Gate audit checks its body position, collision and visual dimensions, and width against the associated opening.
- Every audit error is printed with a stable error code, subject, and measured details.
- When debug_geometry is enabled, build() now returns false if the geometry audit finds errors instead of silently reporting a successful build.

Important:
- This is a diagnostic and correctness pass for the existing rectangular blockout builder. It does not claim that the current generated clinic is a good level design.
- The regression scene must be run in the Godot Editor. Godot was not available in the packaging environment, so this archive has not been runtime-tested here.
