# Level Design Blockout v0.1

## Purpose

This milestone connects the existing `QuestModel` and the new `LevelDesignModel` to a walkable 3D greybox. It deliberately does not add procedural layout algorithms yet. The physical arrangement is authored in a separate Spatial Layout fixture so that design intent, topology, and geometry remain separate data.

## Data flow

```text
sample_clinic.json
    + sample_clinic_level_design.json
        -> LevelModel(quest + survival + level_design)
        -> LevelValidator
        -> LevelDesignValidator

sample_clinic_level_design_layout.json
        -> LevelDesignLayoutValidator
        -> LevelDesignBlockoutBuilder
        -> walkable 3D blockout
```

`LevelDesignModel` describes Places, Subplaces, LevelSpaces, Transitions, Routes, Sequences, Landmarks, Anchors, and EventPlacements.

The Spatial Layout describes only physical realization data:
- `spaces`: axis-aligned rectangular footprints, center and size;
- `transitions`: matching sides, local offsets, opening width and height;
- `anchor_positions`: world positions for semantic Anchors;
- `landmark_positions`: world positions for Level Design Landmarks;
- `player_spawn`: initial player position.

The model does not assume one Quest Location equals one physical room. Several LevelSpaces may refer to the same `quest_location_id`.

## Current blockout capabilities

- 3D floor and wall geometry with collision.
- Rectangular axis-aligned LevelSpaces.
- Shared wall construction: coincident wall segments are merged, and Transition openings are cut from the shared boundary.
- Multiple LevelSpaces within one Quest Location.
- Physically blocked gate transitions linked to QuestModel gate entities.
- Semantic Anchors instantiate interactable Quest entities.
- Landmark placeholders instantiate visible greybox markers.
- Space Area triggers track the current LevelSpace independently from the current Quest Location.
- Quest actions continue to execute through the existing `TextSession` and `ActionExecutor` path.

## Explicit limitations

This is a hand-authored blockout adapter, not an automatic spatial generator.

- Space footprints are axis-aligned rectangles.
- A Transition currently connects two spaces whose boundary ports coincide on opposite sides.
- The first version does not build standalone corridor centerlines or route bends.
- One-way transitions are rejected because reverse traversal is not yet physically enforced.
- Vertical transitions between different floor heights are rejected. Stairwells, ramps, lifts, and multi-floor composition are a separate next task.
- Landmark objects are simple visual placeholders.
- Target properties such as openness, density and visibility are stored in LevelDesignModel but are not yet converted into geometry.
- There is no procedural optimization or algorithm selection in this milestone.

These are intentional boundaries. The goal is to prove that the new semantic and Level Design structure can drive a playable blockout without modifying QuestModel semantics or the old room-per-Quest-Location builder.

## Runtime

Open `gameplay/level_design_blockout.tscn` in Godot Editor and run with F6.

Controls:
- WASD: movement;
- mouse: camera;
- Shift: run;
- E: interact;
- Esc: release/capture mouse.

Default fixtures:
- `tests/fixtures/sample_clinic.json`
- `tests/fixtures/sample_clinic_level_design.json`
- `tests/fixtures/sample_clinic_level_design_layout.json`

## Regression test

Open `tests/level_design_blockout_regression_test.tscn` and run with F6.

Expected final line:

```text
=== LEVEL DESIGN BLOCKOUT REGRESSION TEST PASSED ===
```

The test checks the legacy QuestValidator, LevelDesignValidator, physical layout validation, detection of missing transitions and overlapping spaces, and construction of spaces, entity anchors and the locked archive gate.

Godot Editor execution is required. Static JSON checks do not substitute for the scene test.

## Next architectural step

Replace the rectangular-only Transition realization with an intermediate spatial representation that can express:
- free-space regions;
- corridor/connector centerlines where needed;
- curved or bent transitions;
- multiple openings on one boundary;
- vertical connectors;
- polygonal and non-rectangular LevelSpaces.

Only after that should candidate spatial generation algorithms be evaluated against the Level Design constraints. The blockout remains the executable reference for validating those algorithms.
