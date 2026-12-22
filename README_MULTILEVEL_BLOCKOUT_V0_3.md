# Multi-Level Blockout v0.3

This is a replacement for the previous experimental multi-level blockout builder and its sample fixture.

## What changed

- Replaced the previous three-box arrangement with a two-level atrium composition: a ground hall, an upper gallery around a large atrium void, and an attached east overlook.
- The upper gallery and east overlook share an exact boundary. Their floors meet; the connecting sides are open. There is no intentional one-metre gap.
- The upper gallery has two distinct floor openings: the large atrium void and a dedicated stairwell opening.
- The single main stair runs through its own opening. It is a straight, 9.4 m horizontal flight over 4 m of rise, with 24 evenly spaced steps and side rails.
- Added a guardrail around the atrium void.
- Floor slabs are now split around all openings, not just the first opening in the list.
- Lower-level wall height is derived from the next floor elevation so the walls meet the underside of the upper slab instead of stopping well below it.
- Corrected the validator test's old incorrect claim that the fixture contained four spaces. It contains three.

## Files to replace

- `gameplay/multilevel_blockout_builder.gd`
- `tests/fixtures/multilevel_atrium_layout.json`
- `tests/multilevel_layout_validator_test.gd`

## How to test

1. Replace these files in the project.
2. Run `tests/multilevel_layout_validator_test.tscn` with F6.
3. Run `gameplay/multilevel_blockout.tscn` with F6.
4. Inspect the scene from the generated camera. The intended composition is a large two-storey atrium, a visible upper gallery/overlook, a central void, and one stair flight in a separate narrow opening.

## Limitations

This is still a hand-authored fixture and a geometry prototype, not a procedural layout generator. It does not yet validate the stair's collision path with a CharacterBody3D, test head clearance, or generate floor plans from a higher-level spatial graph. The validator currently checks structural connectivity and bounds, not all physical clearances.

The GDScript has not been run in Godot as part of this archive build. Run the two scenes above before treating the result as verified.
