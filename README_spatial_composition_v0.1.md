# SpatialCompositionModel v0.1

This package adds an abstract 2D spatial-composition contract. It does not replace or modify `LevelDesignModel`, `LevelDesignLayout`, or the existing Blockout pipeline.

## Files

- `abstract_level/model/spatial_composition_model.gd` — data model and dictionary serialization.
- `gameplay/spatial_composition_validator.gd` — structural and geometric validation.
- `tests/spatial_composition_validator_test.gd` — focused regression tests.
- `tests/spatial_composition_validator_test.tscn` — scene to run with F6.

## Schema v1

Top-level fields:

- `schema_version`: `1`.
- `composition_id`: stable composition identifier.
- `source_topology_id`: optional source topology identifier.
- `start_region_id`: optional region used as connectivity traversal origin.
- `coordinate_system`: `{ "units": "meters", "plane": "xy" }`.
- `regions`: indexed entities with `id`, `kind`, and `polygon` (`[[x, y], ...]`). Polygons may be concave, but must be simple and have non-zero area.
- `ports`: indexed entities with `id`, `region_id`, `position`, `normal`, and `width`.
- `connectors`: indexed entities with `id`, `kind`, `from_port_id`, `to_port_id`, and `path` (`[[x, y], ...]`). A connector is a route between regions, not necessarily a corridor or a room-to-room doorway.
- `landmarks`: indexed entities with `id`, `region_id`, and `position`.
- `fields`: indexed scalar fields with `id`, `field_type`, and `values` mapping region IDs to numbers. Optional `range` is `[min, max]`.
- `constraints`: indexed entities with `id`, `kind`, `region_ids`, and optional `params`.

All indexed collections are arrays in serialized dictionaries and become dictionaries keyed by `id` in memory.

## Validation scope

The validator checks schema version, required identity, coordinate convention, IDs and source parsing issues, polygon validity (including self-intersection), port references and containment, connector port references and path endpoints, single-connector port ownership, region connectivity, landmark containment, field values/ranges, and constraint region references.

It intentionally does not validate polygon-to-polygon overlap, connector-vs-region intersections, route clearance, line of sight, 3D geometry, collision, navigation, or gameplay reachability. Those checks belong to later synthesis/realization stages and should not be implied by this contract.

## Integration

Copy the package paths into the project root, preserving folders. Open `tests/spatial_composition_validator_test.tscn` and run with F6. Do not add this model to `LevelDesignModel` yet; it remains a separate intermediate representation.
