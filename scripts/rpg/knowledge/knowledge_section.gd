class_name KnowledgeSection
extends Resource

## 在本词条内稳定的锚点。
@export var anchor: StringName
## 章节标题。
@export var title: String
## 原创正文；不执行 BBCode。
@export_multiline var body: String
## 公开条件白名单。
@export var requires: PackedStringArray
