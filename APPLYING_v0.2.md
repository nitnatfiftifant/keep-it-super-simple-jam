# Applying the v0.2 core patch

This folder is an overlay for the repository root `nitnatfiftifant/keep-it-super-simple-jam`.

1. Download and extract the archive.
2. Copy the contents of this folder into the repository root, preserving paths and allowing replacement of existing files.
3. Keep unrelated repository files (`.gitignore`, `.editorconfig`, icon files, generated `.uid` files) untouched.
4. Open the project in Godot 4.x and run:

   ```bash
   godot --headless --path . --script res://tests/text_mode_smoke_test.gd
   ```

5. Commit the merged files after the local Godot run passes.

Existing files replaced by this patch:

- `README.md`
- `SPEC.md` (only a link to the implementation addendum is added)
- `tests/text_mode_smoke_test.gd`
- `tests/fixtures/sample_clinic.json`

New files:

- `SPEC_ADDENDUM_v0.2.md`
- `abstract_level/model/level_model.gd`
- `abstract_level/model/world_state.gd`
- `abstract_level/model/condition_evaluator.gd`
- `abstract_level/model/action_executor.gd`
- `abstract_level/analysis/reachability_solver.gd`
- `abstract_level/validation/level_validator.gd`
- `abstract_level/simulation/text_session.gd`
- `tests/text_mode_demo.gd`
- `tests/fixtures/mission_only_sample.json`

The previous `sample_clinic.json` test data is replaced with schema v2, where locations are stored in one canonical `locations` dictionary rather than duplicated as gameplay entities.
