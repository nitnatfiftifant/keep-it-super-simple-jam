SPATIAL LAYOUT VALIDATOR API FIX

Replace this file:
  gameplay/spatial_layout_validator.gd

Cause:
  The validator still called CorridorRouter.plan(model, layout), but the current
  router API exposes route(start, finish, rooms, corridor_width, reserved_cells).
  This obsolete call caused:
  Static function "plan()" not found in base "SpatialCorridorRouter".

Change:
  Removed the stale preload and plan() preflight call. Structural validation of
  rooms, dimensions, entity positions and player spawn remains intact.
  Actual corridor routing is performed by SpatialLevelBuilder with the current
  SpatialCorridorRouter.route() API. If a route cannot be built, the builder
  reports the affected connection and aborts geometry assembly.

No Godot compile or runtime test was performed. Replace only this file.
