# Applying the editor-first test bench

This increment changes only the project launch scene and adds an editor test bench. It does not modify the abstract model implementation or its JSON fixtures.

## Files in this overlay

- `project.godot` — sets `tests/editor_test_runner.tscn` as the project main scene.
- `README.md` — replaces the headless-first startup instructions with editor-first instructions.
- `tests/editor_test_runner.tscn` — a minimal Control scene.
- `tests/editor_test_runner.gd` — builds the UI, runs 15 regression checks, supports fixture selection and interactive text commands.

## Apply

Extract the overlay into the root of the existing Godot project and allow these files to replace the existing `project.godot` and `README.md`.

Then open/import the project in Godot 4.x and press **F5**. Alternatively, open `tests/editor_test_runner.tscn` and press **F6**.

## Notes

- The original `tests/text_mode_smoke_test.gd` is preserved as an optional CLI test for future automation.
- Manual testing no longer requires `--headless` or command-line script execution.
- The editor runner is a test harness, not a game UI and not a level generator.
- Runtime verification still needs to be performed in the user's Godot installation.
