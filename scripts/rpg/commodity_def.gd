class_name CommodityDef
extends Resource

## 编辑器中的专属知识库说明。
@export var codex_notes: KnowledgeNotes

## 商品唯一标识。
@export var id: StringName = &""
## 商品展示名称。
@export var display_name: String = ""
## 商品背景与商业吐槽描述。
@export var description: String = ""
## 基准单价（信用点）。
@export var base_price: int = 100
## 单位占用的货舱体积。
@export var cargo_volume: int = 1
## 商品分类标识（如 mineral、energy、luxury、contraband）。
@export var category: StringName = &"mineral"


static func make(
		p_id: StringName,
		p_name: String,
		p_desc: String,
		p_base_price: int,
		p_volume: int = 1,
		p_category: StringName = &"mineral"
	) -> CommodityDef:
	var item := CommodityDef.new()
	item.id = p_id
	item.display_name = p_name
	item.description = p_desc
	item.base_price = p_base_price
	item.cargo_volume = maxi(1, p_volume)
	item.category = p_category
	return item
