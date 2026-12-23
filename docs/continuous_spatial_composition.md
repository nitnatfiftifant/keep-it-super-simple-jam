# Continuous spatial composition

## Pipeline after this update

`LevelDesignModel` and `SpatialDemand` remain the semantic input. The composer
still preserves every authored `LevelSpace` and `Transition`; it does not invent
or delete graph edges.

`LevelDesignSpatialComposerV3` now solves macro-space positions continuously.
It seeds a graph-derived arrangement, relaxes transition springs and room
repulsion, keeps vertically connected spaces aligned in X/Z, resolves residual
room intersections, and reserves corridor clearance. It then emits the same
Architectural Layout v1 contract consumed by the existing synthesis layer.

`LevelDesignSpatialComposerV4` applies shape profiles to the room envelopes and
routes connector centerlines. It tests straight, centered, early, late and
S-shaped paths, then validates the resulting polygon footprints against
same-floor rooms and other connectors. If refinement fails, it requests up to
three alternate continuous macro layouts before failing. A route is never
allowed to change the mission graph.

The polygonal blockout builder delegates structural checks to the legacy
validator, but replaces its obsolete straight-corridor intersection checks with
validation of the actual routed polygon footprints. Cross-floor X/Z overlap is
not treated as a physical collision.

## Failure policy

The composer requests several independently seeded candidate layouts and scores
valid results. If every continuous candidate fails, V2 is attempted as a
compatibility fallback. The selected layout includes `embedding_method`, and
composition diagnostics expose whether that fallback was used. A fallback must
not be described as a successful continuous layout.

All explicit topology edges remain mandatory. If a valid embedding cannot be
found, generation fails rather than silently dropping a connection.

## Current limitations

- Macro-space envelopes and doorway ports remain axis-aligned.
- The continuous solver uses a force-based layout and local overlap resolution;
  it is not a globally optimal packing solver.
- Connector routing searches a bounded set of centered, early, late and
  S-shaped curves. It is not a general obstacle-avoiding path planner.
- Room-internal composition continues to use the existing rectangular
  center/size contract. Polygon-aware placement of every fixture and partition
  is a separate task.

The regression scene runs authored spatial fixtures and quest-only scenarios
through the same bootstrap path used by the game. It also has a synthetic
shared-wall case to verify that door portals remain coincident within the
physical validator tolerance. It validates structure, room composition and
the polygonal geometry contract. It does not replace runtime navigation or
physical traversal tests.
