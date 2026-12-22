RPD bootstrap adapter correction

Replace:
res://abstract_level/generation/quest_location_bootstrap_adapter.gd

with the included script.

Only the provisional QuestLocation->LevelDesign bootstrap geometry mode changes:
- bootstrap transitions use shared_wall portals so the existing orthogonal composer can lay out the high-degree hub and 5-edge loop;
- authored LevelDesign transitions are unchanged and can still use geometry_mode=connector;
- QuestModel, LevelModel, SpatialDemand, Composer, and ArchitecturalBlockoutBuilder are not changed.

This produces a topology-preview blockout, not a reconstruction of actual RPD corridor geometry.
