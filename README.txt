Corridor network rebuild

Replace:
  gameplay/spatial_level_builder.gd
Add:
  gameplay/spatial_corridor_router.gd

What changed:
- Horizontal corridors are routed on a shared 2D grid using A*.
- Room footprints are expanded by half the corridor width plus clearance and treated as obstacles.
- Each corridor route is reserved before the next route is planned, preventing unrelated routes from crossing or merging just because they are nearby.
- Corridor floors and walls are generated from the union of occupied grid cells. Shared internal edges are omitted, so T-junctions and crossings within the same connected route footprint do not receive duplicate internal walls.
- Existing room walls retain door openings; the corridor network reaches those openings through short connector segments.
- Vertical links remain separate and are not part of this horizontal-network pass.

Important limitations / verification:
- Godot was not available in this environment. This package has not been compiled or run in Godot.
- This is a first network topology pass. Dense maps can legitimately fail routing if there is no clearance for independent corridors; the builder returns an error instead of silently overlapping geometry.
- The current implementation rasterizes corridor footprints on a 0.9 m grid. The nominal corridor width is 2.7 m.
- Existing vertical-link behavior is intentionally left separate; this update does not claim to fix stairwell geometry.
- Please test a T-junction, a four-way junction, and two parallel links before relying on a larger fixture.
