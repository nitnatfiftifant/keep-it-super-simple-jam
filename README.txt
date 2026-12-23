CONTINUOUS SPATIAL COMPOSITION UPDATE
====================================

WHAT CHANGES
------------

1. level_design_spatial_composer_v3.gd is replaced with a continuous graph
   embedding solver. Space centers are no longer selected from a fixed list of
   orthogonal offsets. The solver uses graph springs, room-envelope separation,
   vertical alignment groups and reserved corridor clearance. It keeps the
   existing schema_version=1 Architectural Layout contract.

2. level_design_spatial_composer_v4.gd refines that layout into metric polygon
   boundaries and tests centered, early, late and S-shaped connector bends.
   When V4 cannot route a connector, it asks V3 for up to three alternate
   continuous macro layouts before reporting failure. Obstruction checks are
   floor-aware.

3. polygonal_architectural_blockout_builder.gd validates the actual routed
   connector footprints instead of rejecting them because the obsolete straight
   endpoint rectangle overlaps a room. It also contains the closed-slab floor
   mesh/collision fix from the previous update.

4. A regression scene covers 20 project fixtures plus a dedicated synthetic
   shared-wall case: authored LevelDesign models, Quest packages routed through
   the bootstrap adapter, the authored RPD model and a mission-only case that
   must be skipped. It checks topology preservation, connector output, Room
   Composition and polygonal architecture validation. The log reports legacy
   fallback use and how many alternate macro layouts V4 had to request.

INSTALL
-------

Copy these files into the project, preserving their paths and replacing files
with the same names:

  abstract_level/generation/level_design_spatial_composer_v3.gd
  abstract_level/generation/level_design_spatial_composer_v4.gd
  gameplay/polygonal_architectural_blockout_builder.gd

Add these files:

  tests/continuous_spatial_composer_regression_test.gd
  tests/continuous_spatial_composer_regression_test.tscn

The archive deliberately does not replace
gameplay/procedural_architectural_level.gd, so local integration changes are
not overwritten. Verify that this entry point preloads
level_design_spatial_composer_v4.gd, calls its compose_candidates(), and uses
PolygonalArchitecturalBlockoutBuilder for synthesis. V4 prints
[SPATIAL COMPOSITION] when its refinement stage actually runs.

TESTING IN GODOT EDITOR
-----------------------

1. Open tests/continuous_spatial_composer_regression_test.tscn.
2. Run it with F6.
3. Check the [SPATIAL TEST] lines. Each case reports PASS or FAIL and includes
   the selected embedding method, legacy fallback status and retry count. The
   mission_only_sample fixture is deliberately SKIP because it has no spatial
   Quest Locations to compose. The synthetic_shared_wall case separately tests
   coincident doorway ports without a corridor node.
4. Run the normal generator scene with F5.

The main diagnostic to inspect is:

  [SPATIAL COMPOSITION] embedding=continuous_force_layout legacy_fallback=false

The older [SPATIAL COMPOSER V3] message can still appear because V3 is the
macro-space solver used inside V4; it does not identify which outer stage is
currently wired by itself.

If legacy_fallback=true, all requested continuous candidates failed and the
compatibility V2 orthogonal composer was used. This is visible in the log and
is not counted as a continuous result.

SCOPE AND LIMITS
----------------

This is a real change to macro-space placement, not a fully freeform 3D level
solver. Space envelopes and their transition ports are still axis-aligned.
The room contours and corridor centerlines are polygonal/curved, but arbitrary
room rotation, arbitrary multi-region packing and a general visibility-graph or
A* corridor router are not implemented here.

The regression scene is intended to expose scenario-specific failures before
using the normal scene. The scripts have been statically inspected, but this
update was not executed in Godot in the build environment. The Editor regression
run is therefore required before treating the update as runtime-verified.
