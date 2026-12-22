Basement action interaction fix

Replace gameplay/clinic_3d.gd with the included file.

Cause:
The RE9 Grace Basement fixture uses actions with verb "act" for the chemical
and storage distributors, opening the hatch, and exiting. The 3D runtime handled
only take/use/inspect, so these interactions returned "Нет подходящего действия."

Fix:
The runtime now maps verb "act" to TextSession's supported command:
  действие <action_id>

No quest data, spatial layout, corridor geometry, or TextSession code is changed.

Godot Editor runtime verification was not performed in this environment.
