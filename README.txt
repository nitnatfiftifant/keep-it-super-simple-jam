Spatial Composition tab title fix

Replace:
  workbench/spatial_composition_preview.gd

Change:
  TabContainer.set_tab_title() is deferred until the TabContainer has finished
  registering its dynamically-added child tab. No generator/refiner logic changed.

Test in Godot 4.8 beta2:
  1. Run the project with F5.
  2. Open the Topology tab.
  3. Confirm that the Spatial Composition tab appears and can be selected.
  4. Confirm the composition canvas and diagnostics are visible.

This source replacement has not been executed in Godot in this environment.
