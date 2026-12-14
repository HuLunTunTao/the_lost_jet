class_name StationMarketState
extends RefCounted

## 单座空间站的商品市场状态，按库存与目标库存比值实时浮动定价。

const MIN_PRICE_MULTIPLIER: float = 0.45
const MAX_PRICE_MULTIPLIER: float = 1.90
const SELL_SPREAD: float = 0.92

var station_id: StringName = &""
var station_name: String = ""
## 所属企业标识，为 Phase 2 骑砍商队与股权穿透预留挂钩点。
var company_id: StringName = &""
## commodity_id -> { "stock": int, "target_stock": int, "base_price": int, "bias": float }
var entries: Dictionary = {}


func configure_entry(
		commodity_id: StringName,
		base_price: int,
		stock: int,
		target_stock: int,
		bias: float = 1.0
	) -> void:
	entries[commodity_id] = {
		"stock": maxi(0, stock),
		"target_stock": maxi(1, target_stock),
		"base_price": maxi(1, base_price),
		"bias": clampf(bias, 0.4, 2.5),
	}


func has_commodity(commodity_id: StringName) -> bool:
	return entries.has(commodity_id)


func stock_of(commodity_id: StringName) -> int:
	if not entries.has(commodity_id):
		return 0
	return int(entries[commodity_id]["stock"])


func target_stock_of(commodity_id: StringName) -> int:
	if not entries.has(commodity_id):
		return 1
	return int(entries[commodity_id]["target_stock"])


func price_multiplier(commodity_id: StringName) -> float:
	if not entries.has(commodity_id):
		return 1.0
	var row: Dictionary = entries[commodity_id]
	var stock := float(row["stock"])
	var target := float(maxi(1, int(row["target_stock"])))
	var bias := float(row["bias"])
	# 库存低于目标时涨价，高于目标时打折；用平滑比值避免 stock=0 除零。
	var scarcity := (target + 4.0) / (stock + 4.0)
	return clampf(scarcity * bias, MIN_PRICE_MULTIPLIER, MAX_PRICE_MULTIPLIER)


func buy_price(commodity_id: StringName) -> int:
	if not entries.has(commodity_id):
		return 0
	var base := float(entries[commodity_id]["base_price"])
	return maxi(1, int(round(base * price_multiplier(commodity_id))))


func sell_price(commodity_id: StringName) -> int:
	var buy := buy_price(commodity_id)
	if buy <= 0:
		return 0
	return maxi(1, int(floor(float(buy) * SELL_SPREAD)))


func execute_buy(commodity_id: StringName, quantity: int) -> int:
	if quantity <= 0 or not entries.has(commodity_id):
		return 0
	var row: Dictionary = entries[commodity_id]
	var available := int(row["stock"])
	var taken := mini(available, quantity)
	if taken <= 0:
		return 0
	var total_cost := 0
	for _i in taken:
		total_cost += buy_price(commodity_id)
		row["stock"] = int(row["stock"]) - 1
	return total_cost


func execute_sell(commodity_id: StringName, quantity: int) -> int:
	if quantity <= 0 or not entries.has(commodity_id):
		return 0
	var row: Dictionary = entries[commodity_id]
	var total_gain := 0
	for _i in quantity:
		total_gain += sell_price(commodity_id)
		row["stock"] = int(row["stock"]) + 1
	return total_gain
