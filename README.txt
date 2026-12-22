LEVEL DESIGN BLOCKOUT GEOMETRY FIX

Replace:
  gameplay/level_design_blockout_builder.gd

Add:
  tests/level_design_blockout_geometry_regression_test.gd
  tests/level_design_blockout_geometry_regression_test.tscn

FIX
The wall generator previously passed local ranges [-size/2, +size/2] into the merge/build stage,
which interpreted them as world coordinates. Walls belonging to spaces whose centers were not
near the origin were therefore built around world origin while floors remained at the correct
positions. The builder now converts wall ranges and opening intervals to world coordinates before
merging and instantiating wall segments.

DIAGNOSTICS
The builder now prints a geometry trace to Godot Output by default:
  SPACE bounds
  OPENING ports and widths
  WALL_INPUT local-to-world opening conversion and solid intervals
  WALL_BUILT final segment center/size and source spaces
  GATE center/size/port
  AUDIT basic checks of generated wall dimensions and collision nodes

Set builder.debug_geometry = false to disable the trace after diagnosis.

TEST
Open tests/level_design_blockout_geometry_regression_test.tscn and run it with F6.
It checks that records_storage walls are generated at world X=-25 and X=-20, rather than near X=0.

Also run the existing tests/level_design_blockout_regression_test.tscn with F6.

This archive has not been run in Godot in this environment. The Editor/F6 tests must be run locally.
