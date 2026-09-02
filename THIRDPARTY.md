# Third-party

## GDQuest Harvester laser VFX

Player laser visuals are transplanted from
[gdquest-demos/godot-2d-space-game](https://github.com/gdquest-demos/godot-2d-space-game)
(Harvester), not a from-scratch rewrite.

Copied into `scene/vfx/laser_beam/`:

| This repo | Upstream |
| --- | --- |
| `scene/vfx/laser_beam/laser_beam.gd` | `project/vfx/laser_beam/laser_beam.gd` (MIT) |
| `scene/vfx/laser_beam/laser_beam.tscn` | `project/vfx/laser_beam/laser_beam.tscn` (MIT) |
| `scene/vfx/laser_beam/glowing_circle.png` | `project/vfx/glowing_circle.png` (CC-BY-NC-SA 4.0) |
| `scene/vfx/laser_beam/GDQUEST_LICENSE.txt` | `LICENSE` |

Damage-over-time numbers come from `project/ships/guns/laser_gun/laser_gun.tscn`
(`damage_per_second = 300`). The rest of Harvester is not included.

Copyright (c) 2020-present GDQuest.
See `scene/vfx/laser_beam/GDQUEST_LICENSE.txt`.
