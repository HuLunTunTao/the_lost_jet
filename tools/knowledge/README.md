# 编辑正式重力井

打开 `scene/world/wells/qiming_hub.tscn`、`red_iron_belt.tscn` 或 `shattered_rim.tscn`。这就是实际游戏会加载的场景，不是资料代理场景。

1. 在 `CelestialLayer/PlanetParallax` 下实例化 `scene/vfx/planet.tscn`，在 2D 视图拖到需要的位置。在行星检查器填写「世界身份」的稳定 ID 与正式名；可直接调直径、颜色、光照、云层和动画。不想共用现有视差偏移时，新建一个同类型的 `Parallax2D` 并填写它的 `scroll_offset`。恒星同理，放在恒星视差层。站点和门直接放在 `WorldObjects` 下；一个正式井恰好一座门。
2. 可在「知识库」填 `KnowledgeNotes`，不重复录入所在地、类型、报价或可达性。复制节点后换一个新 ID 并在「项目 → 工具」选「独立化所选实体知识文案」；它复制文案及章节，而不会自动重编号。原 ID 要保留时只改正式名称。删除有引用的节点后，按构建错误定位并修正引用。
3. 保存，插件会刷新轻量索引；F5/F6 前还会再确认。可在工具菜单主动重建或检查。新增井时继承 `scene/ground/gravity_well_ground.tscn`，把场景放在 `scene/world/wells/`，填写根节点的井配置、有效主站与相邻井，保存即可。非空间的商品、独立故事和机制文章仍从各自领域目录编辑。

不要手改生成的 `resource/rpg/wells/*.tres` 或 `resource/rpg/knowledge/world_catalog.json`。命令行在项目根目录启动：

```sh
AUTOMATED_TEST_MUTE_AUDIO=1 godot --headless --path . -s res://tools/knowledge/build_catalog.gd -- --build
AUTOMATED_TEST_MUTE_AUDIO=1 godot --headless --path . -s res://tools/knowledge/build_catalog.gd -- --check
```

用 `tools/knowledge/export_world.sh <现有预设名> <输出路径>` 发布，旧产物、悬空关系和无效场景都会返回非零并停止。保留全资源及目录 JSON；不要仅导出从入口场景可树状追踪的资源。导出前按目标平台准备匹配的 Godot 模板与原生战斗库。

运行中的建撤站、运营方、交易和披露仅属于当前会话，不写回场景。场景预览仍使用同一份提取后的实际外观，无须在知识库再创建一个天体。
