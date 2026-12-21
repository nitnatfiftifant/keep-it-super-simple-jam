# Abstract Level Generator — implementation addendum v0.2

This addendum records implementation decisions made while turning the v0.1 specification into a reusable text-mode core. It does not replace the broader design specification.

## 1. Scope of this increment

This increment implements a **hand-authored model interpreter**, not a procedural generator. Its purpose is to prove that arbitrary model data can be loaded and played without hard-coded scenario logic.

Included:

- `LevelModel`: loads entities, actions, relationships, beats and optional abstract locations.
- `WorldState`: stores the changing state of a playthrough.
- `ConditionEvaluator`: evaluates declarative prerequisite expressions.
- `ActionExecutor`: applies declarative effects transactionally; a failed effect rolls the state back.
- `ReachabilitySolver`: bounded BFS over abstract world states, including inspection, movement and declared actions.
- `LevelValidator`: combines structural checks, the strict reveal-before-key rule and reachability results. It skips BFS when structural errors are present, rather than trying to simulate malformed data.
- `TextSession`: exposes a small command interface for manual playtesting.
- `text_mode_demo.gd`: prints a deterministic mission-only playthrough in headless mode.
- Two fixtures: `mission_only_sample.json` and `sample_clinic.json` (spatialized).

Not included yet:

- Procedural content generation.
- Automatic beat scheduling or metric scoring.
- Full reachability search / exhaustive state exploration.
- Enemy combat simulation or probabilistic resource consumption.
- Puzzle-specific input parsers and rich dialogue.

## 2. Canonical data contract

### 2.1 Entities and locations are separate registries

`entities` contains gameplay entities only: items, gates, mechanisms, threats, puzzles, tasks, information and objectives.

`locations` is a separate dictionary keyed by location ID. This is the canonical spatial-topology registry. A location may contain `name`, `reveals` and `connections`. Entities and actions may refer to a location using `location_id`.

Do not duplicate a location as both an `abstract_location` entity and a `locations` entry. If a location needs gameplay behaviour, represent that behaviour with an entity placed at the location.

A mission-only model has no `locations` dictionary and no `start_location_id`. This is intentional: it proves that the mission graph can exist without spatial topology.

### 2.2 Actions are data

An action has:

- `id`: unique stable identifier;
- `verb`: text-session verb such as `take`, `use`, `inspect` or `solve`;
- `target_id` and optional `item_id`;
- optional `location_id`;
- `prerequisite`: a condition expression;
- `effects`: ordered effect declarations;
- optional `one_shot`, `allowed_options`, `label` and `success_message`.

The interpreter does not contain scenario-specific branches. It looks up an action by its data fields and runs its conditions/effects.

### 2.3 Condition operators implemented

- `ALL`, `ANY`, `NOT`
- `HAS_ITEM`
- `FLAG`
- `ENTITY_REVEALED`
- `TASK_COMPLETED`
- `GATE_OPEN`
- `THREAT_RESOLVED`
- `AT_LOCATION`
- `RESOURCE_AT_LEAST`
- `CHOICE`
- `ACTION_COMPLETED`

Conditions return both a boolean result and a human-readable failure reason.

### 2.4 Effect operators implemented

- `REVEAL_ENTITY`
- `ADD_ITEM`, `REMOVE_ITEM`
- `ADD_RESOURCE`, `REMOVE_RESOURCE`
- `SET_FLAG`
- `COMPLETE_TASK`
- `OPEN_GATE`
- `RESOLVE_THREAT`
- `SET_CHOICE`
- `SET_ENTITY_STATE`
- `TRIGGER_EVENT`

Effects are applied transactionally. If an effect fails, the whole action restores the pre-action `WorldState` snapshot.

## 3. Text-session commands

- `look`
- `inspect <entity_id>`
- `move <location_id>` (spatialized models only)
- `take <item_id>`
- `use <item_id> on <target_id>`
- `solve <puzzle_id> <option>`
- `act <action_id>`
- `leads`
- `inventory`
- `state`
- `help`

Mission-only fixtures intentionally reject `move`. Spatialized fixtures use abstract connection records and optional `gate_id`; no coordinates, geometry, collision or navigation data is involved.

## 4. Test coverage in v0.2

The universal test runner covers:

1. Mission-only fixture has no spatial layer.
2. Spatialized fixture has a valid abstract location graph.
3. Mission-only and spatialized structural validation.
4. Geometry fields are rejected by the abstract model validator.
5. `ALL`, `ANY` and `NOT` condition operators.
6. A key cannot be acquired before its lock is discovered.
7. Independent gameplay branches can be completed in either order.
8. Failed multi-effect actions roll back earlier effects.
9. Spatial movement is blocked by a closed abstract gate and becomes possible after unlocking.
10. The validator confirms the mission-only goal is reachable.
11. The validator detects a strict reveal-before-key violation.
12. BFS finds the spatialized goal.
13. A capped search reports `INCONCLUSIVE`, not false success or failure.
14. Mission-only discovery is limited to declared globally inspectable entities; spatial discovery is limited to the current abstract location.
15. The reachability solver does not invent a discovery source for hidden entities.
16. BFS enumerates declared `allowed_options` for puzzle actions and can find a valid downstream choice.

Run from the project root:

```bash
godot --headless --path . --script res://tests/text_mode_smoke_test.gd
```

The GDScript has not been executed in this authoring environment because Godot is unavailable here. Treat the first local Godot run as a required syntax/runtime verification step.

## 5. Next implementation order

1. Run and fix the universal tests in the target Godot version.
2. Add a complete JSON Schema / typed validation pass and more condition/effect operators.
3. Add a generic save/load format for `WorldState` and deterministic action replay.
4. Extend BFS with route reconstruction, state pruning and optional action-cost bounds.
5. Separate `revealed`, `understood` and `resolved` knowledge states.
6. Add an Active Leads calculator and reveal-order diagnostics for lock families.
7. Implement difficulty / density / pacing / nonlinearity reports over multiple legal playthrough traces.
8. Add richer threat, resource, puzzle and information patterns.
9. Only after these steps, implement mission-skeleton generation.

## 6. Known limitations to resolve before calling this a stable API

- `LevelModel.from_dictionary` is a lightweight loader; validation is not yet a complete schema validator.
- The BFS solver is intended for small prototype graphs. It has a state cap and returns `INCONCLUSIVE` when the cap is reached. For `solve` actions it enumerates the declared `allowed_options`; puzzle correctness is represented by downstream conditions such as `CHOICE`, not by a built-in puzzle-answer system.
- The current `TextSession` supports simple whitespace-delimited command arguments; IDs must not contain spaces.
- `inspect` is a simple discovery action. Mission-only entities without a location require `globally_inspectable: true`; spatial entities are inspectable at their assigned location, unless explicitly hidden. The final knowledge model should separate `revealed`, `understood` and `resolved` as distinct states.
- Action matching by `verb` / `target_id` / `item_id` is intentionally minimal. A future command can use an explicit `command_pattern` or action selector to support multiple actions on one target.
- Location connections are currently directed records. Reciprocal travel must be declared in both directions unless a future `bidirectional` property is added.
- Metrics are not inferred from arbitrary weights yet. They require a separate calibration and trace-analysis design.
