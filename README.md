# Abstract Level Generator — Godot Editor Test Bench

A minimal Godot 4.x project for developing and testing a **gameplay-first abstract level model**.
The project does not generate geometry, meshes, collision shapes, navigation data or 2D/3D scenes.

## Run from the Godot editor

1. Import/open this folder as a Godot project.
2. Press **F5** to run the project. The main scene is `tests/editor_test_runner.tscn`.
3. Press **Run core tests** to execute the regression suite inside the running scene.
4. Choose either `Mission-only fixture` or `Spatialized clinic fixture` to start a text session.
5. Enter commands in the bottom field and press Enter or **Send**.

You can also open `tests/editor_test_runner.tscn` and press **F6** to run that scene directly.

## Editor test bench controls

- **Run core tests** — runs 15 core checks and prints PASS/FAIL results in the output panel.
- **New session** — resets the currently selected fixture.
- **Run sample route** — plays a small scripted route, including an expected early blocked action.
- **Mission-only fixture** — tests gameplay dependencies without any abstract locations.
- **Spatialized clinic fixture** — adds abstract locations and gated movement to the same basic dependency pattern.
- **Command input** — supports `help`, `look`, `inspect <id>`, `move <location>`, `take <item>`, `use <item> on <target>`, `solve <puzzle> <option>`, `act <action_id>`, `leads`, `inventory` and `state`.

## Optional command-line test

The original SceneTree smoke-test remains available for automated checks:

```bash
godot --headless --path . --script res://tests/text_mode_smoke_test.gd
```

This is optional. Normal development and manual testing should use the editor test bench.

## Current implementation order

1. Stabilize `LevelModel`, `WorldState`, conditions and effects.
2. Use the editor test bench to author and manually play hand-authored fixtures.
3. Improve structural validation and state-space reachability.
4. Add measured metrics for complexity, density, difficulty, nonlinearity and pacing.
5. Only then add pattern-based Mission Graph generation.

## Project boundary

Abstract locations are semantic containers used only when a scenario needs a spatial layer. A mission-only scenario is valid without locations. The core model remains independent of presentation and geometry.
