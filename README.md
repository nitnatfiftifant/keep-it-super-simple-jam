# Abstract Level Generator Starter

This is a minimal Godot 4.x project scaffold for the first abstract-logic tests.
It contains no 2D/3D scenes, geometry, meshes, collision shapes, or navigation data.

## Run the headless smoke tests

From this directory:

```bash
godot --headless --path . --script res://tests/text_mode_smoke_test.gd
```

Expected output ends with:

```text
--- RESULT: 7 passed, 0 failed ---
```

The script loads `tests/fixtures/sample_clinic.json` and checks:

- unique entity IDs;
- relation references;
- absence of geometry fields;
- reveal-before-key policy;
- key knowledge prerequisite;
- a composite AND gate;
- two valid orders for independent branches.

This is a **smoke-test harness**, not the finished interactive text adventure or procedural generator. It deliberately contains a tiny hand-authored model so the data contract and basic rules can be tested before generation is added.

## First implementation order

1. Extract the inline test logic into reusable `LevelModel`, `WorldState`, and `ConditionEvaluator` classes.
2. Add a command-driven `TextSession` (`look`, `inspect`, `move`, `take`, `use`, `leads`, `inventory`, `state`).
3. Add a `LevelValidator` and state-space reachability search.
4. Add metrics for complexity, density, pacing, difficulty, and nonlinearity.
5. Add a pattern-based mission graph generator.

See `SPEC.md` for the full design and implementation specification.

## Important limitation

Godot is not installed in the authoring environment used to prepare these files, so the GDScript smoke test could not be executed here. The project and script are written for Godot 4.x syntax; run the command above in the target Godot installation before building further on them.
