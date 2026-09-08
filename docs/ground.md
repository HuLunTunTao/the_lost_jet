# Ground 场景

`scene/ground/` 下的可玩战场，根节点 `Node2D`，继承 `class_name Ground`。

场景契约、HUD 槽位、`FleetSpawner`、综合压测等见 [`AGENTS.md`](../AGENTS.md) §场景契约 与 [`performance/README.md`](performance/README.md)。

## multiplayer_ground（遗产联机地图）

`res://scene/ground/multiplayer_ground.tscn`

- 最大活动范围：(0,0) → (10000,10000)
- 可视背景范围：(-1000,-1000) → (11000,11000)（边界外扩，避免贴边时露出空白）

新战斗与联机验收以 `Ship` + `player_hud` 路径为准，见 AGENTS.md。
