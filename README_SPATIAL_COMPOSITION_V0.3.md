# Spatial Composition v0.3 — Geometric Diagnostics

This increment adds a non-mutating diagnostic pass. It does not change the v0.2 model, converter, or structural validator.

## New file

- `gameplay/spatial_composition_analyzer.gd`

## Tests

- `tests/spatial_composition_analyzer_test.gd`
- `tests/spatial_composition_analyzer_test.tscn`

Run the test scene with F6.

## What is measured

1. Pairwise region polygon intersections. Bounding boxes are used as a broad-phase filter; polygon edge intersections and containment are checked in the narrow phase.
2. Connector path intersections with regions other than its two endpoint regions.
3. A compact report with counts, entity IDs, and WARNING diagnostics.

## Important distinction

`SpatialCompositionValidator` continues to validate the schema and graph connectivity. `SpatialCompositionAnalyzer` reports geometric conflicts separately and does not invalidate a composition. This is deliberate: v0.2 layouts have not yet been optimized to avoid overlap, so turning these findings into hard validation errors would conflate a newly measured quality defect with a broken data contract.

The analyzer does not repair geometry, route connectors, test port clearance, test connector width, or prove 3D navigability. Endpoint regions are excluded from connector obstruction checks so that a route leaving/entering its own region is not incorrectly flagged. A future route validator should test the connector's departure and arrival corridors explicitly.
