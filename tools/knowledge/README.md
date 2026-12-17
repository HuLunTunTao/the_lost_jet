# 维护舰载知识库

**新建行星**：在 `scene/world/catalog/` 打开对应井的编辑场景。复制行星放置节点，调整位置，换新的井内实体 ID 和正式名。模板可复用；复制已有文案时将 KnowledgeNotes 和可变章节设为独有。检查器「知识库文案」只填摘要、别名、章节和关联，不重复填类型、所属井或报价。需要另一处展示同一个行星时，添加 WorldReference 并填写实体键，不复制权威放置。关闭编辑场景不会删除实体。

**新增井、独立文章、商品**：新井的编辑场景加入 world_sources.json，定义内声明连接与主站。商品等非空间对象在领域目录添加 typed Resource，不需要登记知识库。没有实体归属的故事和机制才放入 articles 清单（resource/rpg/knowledge/catalog.tres）。正文中的内部引用使用 `[[commodity/fusion_cell|聚变电池]]`；条件支持 story/标记、person/已知人物、company/可见企业、quest_done/任务，不执行表达式。

**构建与打包**：在仓库根目录运行 `python3 tools/knowledge/build_catalog.py`，再运行 `python3 tools/knowledge/build_catalog.py --check` 和 `python3 tools/knowledge/test_build_catalog.py`。不要手改生成的三份井 .tres、world_catalog.json 和 WorldCatalogPaths。需要发布轻量数据、运行场景与延迟图片资源；不要仅导出活动场景的依赖而漏掉通过路径加载的 .tres / .png。

**运行时**：UniverseState 是唯一状态根，knowledge() 是会话只读视图，收藏和最近仅在本局保存。用 allocate_station_id() 后 add_station() 登记新站，删除走 remove_station()；不要自行修改 wells[].stations。退役 ID 不得重用，市场同时解绑。无手写文案照样显示公开事实。新增实体类型需在 KnowledgeRef 和类型规则加适配，不需修改通用 Shell。

**验收**：编辑器 F6 打开 scene/test/knowledge_base_test.tscn，在正式资料、200 井压力和长文缺图三个独立会话中验证。为可拆分的披露章节添加条件，先在未披露状态检查搜索／反向关系／收藏，再披露后撤销并检查标题和内容不残留。无头四组入口见 scripts/test/knowledge_{index,navigation,dynamic,content}_check.gd；项目要求通过 deferred_check_runner 启动。实际窗口和物理手柄单独验收。

**字体**：平板使用 Fusion Pixel 12px 等宽简体。`project.godot` 关闭动态字体超采样，字体导入关闭抗锯齿、hinting 和亚像素定位。知识库字号收成 12 的整数倍（正文 24、标题 36、辅文 12），不把 12px 设计字号栅格化到 17、22、26。窗口仍按视口比例缩放，不能改成整数倍；节点 `scale` 会让自动换行和容器槽位错开，所以这里用整数倍字号，而不是缩放控件。

**预览与导航**：星图右侧与 Codex 侧栏共用 `350×240` 的 `FieldDiagram` 框，按内框宽高比离屏烘焙；井内预览层使用实体 `position` 排布，空间站 `z` 最高且不被行星遮挡；作者 `composition` 仍可覆盖单点。地图图标等仍用固定 1024×512 `get_preview`。独立恒星走 `scene/vfx/star.tscn` 冻结帧。舰船词条使用 `ship_catalog` 的 `frames_path` 静帧，两种舰体各用自己的图；没有帧时才画分类轮廓。调整排布后若仍见旧图，可删 `user://well_visuals_v1/` 下对应宇宙目录以强制重烘。
