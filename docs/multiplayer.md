# 多人架构说明

## 启动

| 入口 | 做什么 |
|---|---|
| 无参数启动编辑器 / 导出 | `LaunchMenu` — 可选「作为服务器 / 作为客户端 / 单机」 |
| `--server` 命令行参数 | 跳过菜单，直接进入服务器模式。可追加 `--port <n>` 改端口。 |
| `OS.has_feature("dedicated_server")` | 用 `Linux Dedicated Server` 预设导出的二进制自动等价于 `--server`。 |

windowed 服务器会弹出 `ServerRoot`（带 Dashboard）；headless 或独立服务器会只写 stdout 日志，并启动 30s 一次的心跳 log。

## 目录

- `scripts/net/` 网络层
  - `net_constants.gd` — `SERVER_PEER / MAX_ROOM_PLAYERS / MAX_ROOM_TEAMS / TEAM_COLORS`
  - `server_bootstrap.gd` — 开服脚本，建 ENet peer + `NetRoot/Rooms`
  - `lobby_server.gd` (autoload) — 房间/玩家状态、`cs_*` RPC、开局序列、胜负判定、房间重置
  - `lobby_client.gd` (autoload) — `sc_*` RPC、客户端缓存 `current_room_snapshot`、NetRoot 镜像
  - `room.gd` — Room 节点的状态容器
  - `server_root.gd` + `dashboard.gd`
- `scripts/real_scene/page/multiplayer/` 客户端三页
  - `multiplayer_login_page.gd` — 地址/端口/昵称/操作方式
  - `multiplayer_lobby_page.gd` — 大厅房间列表
  - `multiplayer_room_page.gd` — 成员 + 队伍 + ready + 房主 Start
  - `multiplayer_in_game_page.gd` — 游戏进行中的占位页 + game_result_overlay
- `scripts/auto_import/session.gd` — 本地会话状态（`nickname, peer_id, room_id, team_id, hud, last_game_result, input_method, joy_id`）
- `scripts/auto_import/logger.gd` — `GameLog.info/warn/error`，`[HH:MM:SS.mmm][LVL][tag] ...` 格式
- `scene/real_scene/game_scene/multiplayer_ground.gd` — 由 Room 持有的世界实例，含 `world_seed / max_team_size / room_players / auto_spawn_on_ready` 输入

## 节点路径约定

```
/root
├── <current_scene>     # UI 页面：LaunchMenu / LoginPage / LobbyPage / RoomPage / InGamePage / ServerRoot
└── NetRoot             # 持久化，不随 change_scene 销毁
    └── Rooms
        └── Room_<id>
            └── World   # 游戏开始后 instantiate，multiplayer_ground 实例
                ├── MultiplayerSpawner
                └── <planes / bullets / rocks / fuel>
```

服务器和在该房间的客户端都保有相同的路径，才能让 `MultiplayerSpawner` / `MultiplayerSynchronizer` 找到对端节点。

## 通讯协议（LobbyServer / LobbyClient）

### Client → Server（`cs_*`，`@rpc("any_peer", "reliable")`）

| RPC | 作用 |
|---|---|
| `cs_hello(requested_nickname)` | 连上后自报昵称；服务器回 `sc_welcome(assigned, peer_id)` |
| `cs_list_rooms()` | 刷新大厅；回 `sc_rooms_snapshot` |
| `cs_create_room(name, max_players, max_team_size)` | 创建房间，自动加入 |
| `cs_join_room(room_id)` | 加入已有房间 |
| `cs_leave_room()` | 退出当前房间 |
| `cs_set_team(team_id)` | 切队伍；改动会 reset ready |
| `cs_set_ready(ready_flag)` | 切 ready |
| `cs_request_start()` | 仅房主；校验全 ready + ≥2 玩家 + ≥2 队伍后启动 |

### Server → Client（`sc_*`，`@rpc("authority", "reliable")`）

| RPC | 用途 |
|---|---|
| `sc_welcome(nickname, peer_id)` | 昵称最终值（可能带 `_N` 后缀） |
| `sc_error(code, msg)` | 操作被拒（room_full / not_room_host / need_at_least_2_teams 等） |
| `sc_rooms_snapshot(arr)` | 大厅房间列表 |
| `sc_room_added / sc_room_removed / sc_room_summary_changed` | 大厅增量更新 |
| `sc_join_accepted(room_id, snapshot)` | 加入成功；snapshot 含所有成员 |
| `sc_room_snapshot(snapshot)` | 房间增量更新，广播给房内成员 |
| `sc_game_starting(countdown)` | 启动倒计时，UI 仅提示 |
| `sc_game_started(room_id, max_team_size, seed)` | 客户端实例化 World 并切到 in_game_page |
| `sc_game_over(winning_team_id, stats)` | 胜负 overlay；客户端写入 `Session.last_game_result` |
| `sc_room_reset()` | 销毁本地 World 外壳，回 room_page |

### 昵称去重

服务器维护 `nicknames_taken: Dictionary[String, true]`。请求名字冲突时循环追加 `_2 / _3 / ...` 直到空槽。空串回退 `Player`。掉线释放。

## 房间生命周期

1. `cs_create_room` → `_create_room_internal` 建节点 + 广播 `sc_room_added`。
2. `cs_join_room` → `_internal_join_room` 按当前队伍分布自动分配队伍，广播新 snapshot。
3. `cs_set_team / set_ready` 实时推送 snapshot。
4. `cs_request_start` → `_run_start_sequence`：
   - 广播 `sc_game_starting(3)`
   - 倒计时 3s
   - 广播 `sc_game_started(room_id, max_team_size, seed)`
   - 服务器侧 instantiate world，`auto_spawn_on_ready = false`，把 `room_players` 写入
   - 等 1.5s 给客户端时间实例化它们的 World
   - `world.spawn_room_players()` 逐个 spawn 飞机
5. `hit()` 把死亡上报给 `LobbyServer.on_player_died`；按队伍存活数推断胜方。
6. `_end_game_for_room` → `sc_game_over` 广播；8s 后 `_reset_room`：
   - 先 `world.queue_free()` 让 MultiplayerSpawner 把 despawn 发到客户端
   - 再 await 0.3s 等广播落地
   - 然后清 ready / alive，广播 `sc_room_reset`
   - 客户端销毁本地 World 外壳，回 room_page

## 队伍 palette

`NetConstants.TEAM_COLORS`（8 色，Azure / Crimson / Emerald / Amber / Violet / Cyan / Orange / Ivory）。
`resource/shader/team_tint.gdshader` 把贴图 luma 反饱和再乘队伍颜色，保留接近纯白的高光不被染色。`scene/plane/multiplayer_plane.tscn` 的 `AnimatedSprite2D` 上挂 `resource_local_to_scene=true` 的 `ShaderMaterial`，`multiplayer_plane._apply_team_color(team_id)` 时写 `team_color` uniform。

## 常见命令

```bash
# windowed 服务器（编辑器运行 → 菜单 → 作为服务器启动 即可）
godot4 --path . -- --server --port 43003

# headless 服务器
godot4 --headless --path . -- --server --port 43003

# 导出 dedicated server
godot4 --headless --path . --export-release "Linux Dedicated Server" build/server/double_jet_server.x86_64
./build/server/double_jet_server.x86_64 --headless -- --server --port 43003
```

## 排查

- 看服务器 `Dashboard/Logs` 或 stdout。所有状态变化都有 `[INFO][room N] ...` / `[INFO][lobby] ...` 的结构化日志。
- 客户端控制台输出 `[INFO][client] ...` 前缀。
- 出现 `Node not found: NetRoot/Rooms/Room_X/World/...` 类路径错误，先检查两端是否都 instantiate 了 world（seed / max_team_size 是否一致）。
