class_name KnowledgeNotes
extends Resource

## 实体的专属导语，不覆盖正式名称及类型。
@export_multiline var summary: String
## 作者指定的检索别名。
@export var aliases: PackedStringArray
## 公开章节，每节单独控制披露。
@export var sections: Array[KnowledgeSection] = []
## 关联的规范词条键，查询时重新鉴权。
@export var references: PackedStringArray
## 所有条件都需要满足，未知条件默认隐藏。
@export var requires: PackedStringArray
