# 遗产 JetPlane / MultiplayerPlane 笔记

> **已归档（2026-09-08）**。当前主路径为 `Ship` / `Pilot` / `player_hud`，见 [`../../AGENTS.md`](../../AGENTS.md)。

舰船重构测试场景（F6）：`res://scene/test/ship_loadout_test.tscn`

## 部分变量名说明

hp_level:生命值等级，提升后生命值上限增加
power_level:力量等级，提升后武器增强
engine_level:引擎等级，提升后飞机的操纵性、加速度更快

### 程序的架构设计简述：

1. 使用godot的ENetMultiplayerPeer实现多人功能，其原理是主机将所有飞机、石头节点的位置、方向等信息同步给所有的从机，从机将部分按键的数据同步给主机（实际上是同步给所有的设备，这种做法可能会造成网络资源浪费，可能要换为使用rpc），以实现多人游戏。
2. JetPlane/MultiplayerPlane即是玩家操纵的飞机。继承自单人模式下的飞机JetPlane。玩家的经验、hp、等级等飞机相关信息均存储于实例化后的MultiplayerPlane节点，并以在主机上的对等体为准
3. 使用ui/hud/plane_hud统一管理所有的抬头显示



### 部分复杂功能逻辑说明：

约定：

xx::ff表示xx.gd下的ff函数/变量

#### 关于飞机升级

##### 简述：

多人飞机MultiplayerPlane与经验球ExpOrb碰撞，经验球调用飞机上的JetPlane::add_exp_value函数。在加经验后，会检测是否能够升级。如果能够升级，调用MultiplayerPlane::get_level_upgrade_choice。

MultiplayerPlane::get_level_upgrade_choice通过rpc在实际操控该飞机的用户的客户端上执行MultiplayerPlane::on_level_up。MultiplayerPlane::on_level_up会让HUD显示level_up节点。

该节点会发出信号level_up_choice传字符串参数表示玩家选择了哪个升级方向。这个信号由实际操控飞机的用户的设备上的飞机节点绑定到函数MultiplayerPlane::on_level_up_choice。

MultiplayerPlane::on_level_up_choice会使用rpc在主机的该飞机上调用MultiplayerPlane::server_process_level_update完成升级。



飞机的各类属性则由MultiplayerSynchronizer同步到所有用户设备。



##### 术语约定：

主机：游戏的主持人的游戏实例

从机：其他加入游戏的玩家的游戏实例

控制端：实际操纵飞机的玩家的游戏实例，可能是从机，也可能是主机



##### 流程图：

```mermaid
flowchart TD
	A[经验球ExpOrb 碰撞 MultiplayerPlane] --> B[主机执行JetPlane::add_exp_value]
	B --> C{检测是否升级?}
	C -- 否 --> Z[结束]
	C -- 是 --> D["MultiplayerPlane::get_level_upgrade_choice"]
	D --> E["控制端MultiplayerPlane::on_level_up\nHUD 显示 level_up 节点"]
	E --> F["控制端HUD::level_up_choice(choice)\nsignal 发出选择"]
	F --> G["控制端MultiplayerPlane::on_level_up_choice(choice)"]
	G --> H["主机MultiplayerPlane::server_process_level_update(choice)\n主机执行升级逻辑"]

	H-->J["主机MultiplayerPlane下子节点MultiplayerSynchronizer同步属性\n更新到所有客户端"]


```
