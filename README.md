# Abstract Level Generator — Godot starter

This is a Godot 4.x project for testing a gameplay-first abstract level model. It has no 2D/3D scenes, geometry, meshes, collision shapes or navigation data.

## Run the universal core tests

From this directory:

```bash
godot --headless --path . --script res://tests/text_mode_smoke_test.gd
```

Run the text-mode sample as a short transcript:

```bash
godot --headless --path . --script res://tests/text_mode_demo.gd
```

The tests load two data fixtures:

- `tests/fixtures/mission_only_sample.json` — gameplay dependencies without locations or movement;
- `tests/fixtures/sample_clinic.json` — the same core gameplay dependencies assigned to abstract locations with gated connections.

The test suite checks condition operators, reveal-before-key, both orders of independent branches, transactional effect rollback, movement through an abstract gate, structural validation, BFS reachability, explicit discovery sources and puzzle-option branching.

## Implemented core

- `abstract_level/model/level_model.gd`
- `abstract_level/model/world_state.gd`
- `abstract_level/model/condition_evaluator.gd`
- `abstract_level/model/action_executor.gd`
- `abstract_level/analysis/reachability_solver.gd`
- `abstract_level/validation/level_validator.gd`
- `abstract_level/simulation/text_session.gd`

The model interpreter is data-driven. The Clinic scenario is represented in JSON; its rules are not hard-coded into the test runner. For mission-only fixtures, entities without locations are inspectable only when explicitly marked `globally_inspectable`; spatialized entities must be at the current abstract location (unless globally inspectable).

## Text-session examples

For a spatialized session:

```text
look
move records_office
take staff_card
move reception
move generator_room
take fuse
use fuse on power_panel
move reception
use staff_card on archive_gate
move archive
take case_file
state
```

For a mission-only model, use `inspect`, `take`, `use`, `act`, `leads`, `inventory` and `state`. The `move` command is deliberately unavailable because that fixture has no spatial layer.

## Important limitations

This is an interpreter and test harness, not a procedural generator. The BFS reachability solver explores a bounded set of abstract states; it does not yet calculate pacing metrics, generate missions or create spatial layouts.

Godot was not installed in the environment where this increment was prepared. The scripts therefore require a local headless run before being treated as runtime-verified.

See `SPEC.md` for the overall design and `SPEC_ADDENDUM_v0.2.md` for the implementation decisions in this increment.
