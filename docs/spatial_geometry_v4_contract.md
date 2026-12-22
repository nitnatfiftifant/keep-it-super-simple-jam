# Spatial Metrics and Polygonal Geometry v4

## Scope

This iteration extends the existing `LevelDesignModel -> Spatial Demand -> Spatial Composition -> Architectural Synthesis` pipeline. It does not introduce new mission, room, biome, or environment graph types.

`LevelSpace` remains a generic playable area. A forest clearing, cave chamber, corridor, courtyard, and office are all represented by the same `LevelSpace` and are distinguished by gameplay requirements and spatial profiles. Existing `Transition` records remain the only source of inter-space connectivity. The composer must not invent, remove, or reinterpret gameplay links.

## Profile source and precedence

A profile can be authored in any of these locations:

- `LevelDesignModel.spaces[]` as `spatial_character_profile`;
- `LevelDesignModel.spaces[].target_properties.spatial_character_profile`;
- the compatibility alias `target_properties.spatial_profile`;
- the `level_spatial_profile` dictionary exposed by `ProceduralArchitecturalLevel` applies shared defaults to every space.

Precedence is: role defaults -> level profile -> per-space profile. Physical actor clearances are a hard lower bound and cannot be reduced by a gameplay profile. The level profile is the place to inject mission/quest-wide intent; per-space `gameplay_intent` and `tension` record local context. These values are not guessed from quest text automatically in this iteration: they are explicit design inputs, while the actual geometry is driven by the authored metric, shape, and environment fields.

Transitions accept `spatial_character_profile` or `spatial_profile` at the transition root.

## Actor profile

The actor profile describes the actual playable character, not an arbitrary industry-standard human. Values are metres unless stated otherwise.

| Field | Meaning | Default |
|---|---|---:|
| `capsule_radius_m` | Character collision capsule radius | 0.32 |
| `height_m` | Standing collision height | 1.80 |
| `turning_radius_m` | Minimum practical turning radius | 0.48 |
| `side_clearance_m` | Clearance on each side | 0.10 |
| `overhead_clearance_m` | Clearance above the character | 0.15 |
| `step_height_m` | Maximum traversable step | 0.30 |
| `max_slope_degrees` | Maximum traversable slope | 38 |

`clear_width_m` starts at the physical capsule diameter plus side clearances; `turning_diameter_m` is a separate room/interior turning requirement. The legacy `min_width_m` remains a room-envelope dimension and is not reused as a passage clearance. `clear_height_m` is at least actor height plus overhead clearance. Connector width is at least capsule diameter plus side clearances. V4 also erodes each candidate floor polygon by the larger of actor turning radius and capsule radius, plus side clearance. A candidate is rejected unless a non-trivial standing/turning region remains. Curved connector centerlines use a sampled smooth lateral offset with zero lateral derivative at the portal endpoints, then are checked approximately against the actor turning radius. These checks are stronger than AABB-only validation, but they are not a full capsule sweep or proof of continuous traversability through every doorway and local obstacle. Defaults must be replaced with the actual player controller and collision shape before treating the metrics as project-specific physical guarantees.

## Metric record

A metric record has this shape:

```json
{
  "min": 5.0,
  "target": 8.0,
  "max": 14.0,
  "mode": "hard",
  "weight": 1.0,
  "unit": "m2"
}
```

Supported modes in this iteration:

- `hard`: candidate geometry is rejected outside `min..max`.
- `target`: range is advisory to the composer; deviation from `target` contributes to candidate score.
- `preference`: deviation contributes to candidate score, but does not reject the candidate.

The current polygon composer evaluates `floor_area_m2`, `aspect_ratio`, `compactness`, and `perimeter_m` when corresponding measurements and targets are present. Hard-mode bounds reject candidates; target and preference modes affect scoring without becoming hidden hard limits in V2 sizing. Aspect-ratio targets also become temporary preferred dimension hints for V3, so corridors and other spaces are not all forced towards square footprints. If those hints make the graph impossible to embed, V4 retries with the original demand rather than failing solely because of a soft preference. It measures area, perimeter, compactness, aspect ratio, bounds, vertex count, and the remaining actor standing-region area for each candidate. Actor clear-width and height requirements are propagated into existing demand fields and constrain contour deformation and wall height, but the current standing-region check is not a continuous clearance proof through every part of the room. Other authored metric keys are preserved in the profile for subsequent solver stages but are not yet geometric optimization terms.

## Space profile

Example for a cramped, tense cave chamber:

```json
{
  "spatial_character_profile": {
    "gameplay_intent": "ambush_and_reposition",
    "tension": 0.85,
    "shape": {
      "family": "organic",
      "irregularity": 0.58,
      "feature_spacing_m": 2.0,
      "corner_style": "mixed",
      "rounding_m": 0.25
    },
    "environment": {
      "boundary_mode": "natural",
      "ceiling_mode": "enclosed"
    },
    "metrics": {
      "floor_area_m2": {
        "min": 28.0,
        "target": 42.0,
        "max": 64.0,
        "mode": "hard",
        "weight": 1.0,
        "unit": "m2"
      },
      "aspect_ratio": {
        "min": 1.0,
        "target": 1.45,
        "max": 2.0,
        "mode": "target",
        "weight": 0.7,
        "unit": "ratio"
      },
      "compactness": {
        "min": 0.35,
        "target": 0.58,
        "max": 0.82,
        "mode": "preference",
        "weight": 0.8,
        "unit": "ratio"
      }
    }
  }
}
```

Example for a large open forest clearing:

```json
{
  "spatial_character_profile": {
    "gameplay_intent": "long_range_navigation_and_encounter",
    "tension": 0.55,
    "shape": {
      "family": "organic",
      "irregularity": 0.46,
      "feature_spacing_m": 3.2,
      "corner_style": "mixed",
      "rounding_m": 0.0
    },
    "environment": {
      "boundary_mode": "vegetation",
      "ceiling_mode": "open"
    },
    "metrics": {
      "floor_area_m2": {
        "min": 100.0,
        "target": 180.0,
        "max": 300.0,
        "mode": "hard",
        "weight": 1.0,
        "unit": "m2"
      },
      "aspect_ratio": {
        "min": 1.0,
        "target": 1.6,
        "max": 2.6,
        "mode": "target",
        "weight": 0.6,
        "unit": "ratio"
      },
      "compactness": {
        "min": 0.25,
        "target": 0.55,
        "max": 0.78,
        "mode": "preference",
        "weight": 0.5,
        "unit": "ratio"
      }
    }
  }
}
```

These are profile examples, not universal room presets. `gameplay_intent` and `tension` describe why the profile exists; the actual dimensional and shape requirements are expressed explicitly in `metrics`, `shape`, and `environment`.

## Transition profile

Example for a narrow natural passage with a bend:

```json
{
  "spatial_profile": {
    "path_family": "bent",
    "curvature_m": 0.65,
    "width_variation": 0.12,
    "boundary_mode": "natural",
    "ceiling_mode": "enclosed",
    "metrics": {
      "path_length_m": {
        "min": 2.0,
        "target": 4.5,
        "max": 8.0,
        "mode": "target",
        "weight": 0.7,
        "unit": "m"
      }
    }
  }
}
```

The existing transition determines which spaces are connected. This profile only affects the physical realization of that connection.

## Geometry output

The v4 layout keeps the legacy fields (`center`, `size`, cardinal transition sides, and connector `start`/`end`) so existing gameplay placement, gates, stairs, and room composition can continue to operate.

Additional space fields:

- `boundary`: continuous XZ polygon points in world metres;
- `boundary_mode`: `architectural`, `natural`, `vegetation`, or `open`;
- `ceiling_mode`: `enclosed` or `open`;
- `shape_family` and measured `geometry_metrics`.

Additional connector fields:

- `centerline`: sampled 3D route;
- `left_boundary` and `right_boundary`;
- `footprint`: polygon used for floor and overlap validation;
- `path_length_m`, `boundary_mode`, and `ceiling_mode`.

Polygon floors and ceilings are triangulated from these boundaries. Rectangular vertical openings are removed by splitting the surrounding polygon into simple regions before triangulation, preserving stair and atrium voids. Room wall segments follow polygon edges. Door intervals remain straight and pinned to the existing cardinal ports. A forest profile creates a vegetation boundary blockout; a cave profile creates a faceted natural wall boundary. `ceiling_mode: open` omits ceiling synthesis.

## Current limitations of this first implementation

1. V3 still chooses macro-space positions. Its room embedding remains orthogonal and uses its existing candidate offsets. V4 makes room contours and connector paths non-rectangular inside each legacy macro envelope, but does not yet replace the macro embedding with a fully continuous polygon graph solver. The current contour deformation is bounded inward from the V3 room envelope; it does not yet grow or translate spaces independently.
2. Transition ports still use the legacy cardinal-side contract. Polygon deformation is pinned around openings, so doors and gates remain compatible. Arbitrary-angle ports are a later step. The current V2/V3 transition placement also retains its 6 m maximum connector width; a wider hard transition requirement is not supported by this compatibility bridge.
3. `elliptic` is currently a rounded polygonal contour, not an analytic circle. `triangular` influences the contour profile but does not yet guarantee an exact three-sided primitive. These profiles are safe with the existing ports, but should not be mistaken for a full shape grammar.
4. Cave synthesis currently uses faceted polygon walls and a flat ceiling. Variable-height cave ceilings and continuous terrain height fields are not generated yet.
5. The forest boundary is a blockout row of collision-bearing tree cylinders along the area contour, not a complete forest scattering system.
6. `step_height_m` and `max_slope_degrees` are carried in the actor profile. Terrain synthesis and traversal validation for those properties are not implemented yet. Floors remain planar at the V3 elevation; there is no continuous terrain height field.
7. The existing room-local composer still uses legacy rectangular bounds for local zones and fixtures. Keep its effects shallow until polygon-aware local composition is added.
8. `gameplay_intent` and `tension` are stored as explicit design context. This first iteration does not infer a full spatial profile from quest prose or automatically translate tension into a universal geometric rule; the designer supplies the appropriate metric ranges and shape/environment preferences for that context.

These limitations are explicit so that successful generation is not confused with proof of full geometric freedom. The first goal is to preserve gameplay connectivity while making the physical shell polygon-aware and metrically constrained.
