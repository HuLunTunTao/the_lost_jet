extends "res://scripts/test/governance_test_kit.gd"

func _run() -> void:
	var s := UniverseState.create_new()
	var r := s.governance.region(&"shattered_rim")
	r.service=2
	advance(s,4)
	check(s.get_well_danger(r.well)==2,"安保不提前改善")
	advance(s,1)
	check(s.get_well_danger(r.well)==1 and s.get_well_pirate_count(r.well)==2,"改善只减一档，入井单位数一致")
	r.service=0
	advance(s,4)
	check(s.get_well_danger(r.well)==1,"不立即恢复")
	advance(s,1)
	check(s.get_well_danger(r.well)==2,"五期恢复")
	for row: Dictionary in r.periods:
		check(row.opening+row.retained-row.cost==row.closing,"周期财政恒等式")
	var tight := UniverseState.create_new()
	var state := tight.governance.region(&"red_iron_belt")
	tight.ledger.external(state.treasury,2-tight.ledger.cash(state.treasury),"预算测试")
	state.open_period(0,2)
	state.service=2
	tight.governance.close_period(tight)
	check(state.periods[0].actual==1 and state.periods[0].cost==2 and tight.ledger.cash(state.treasury)==0,"只能实付标准，恰好耗尽")
	state.open_period(1,0)
	tight.governance.close_period(tight)
	check(state.periods[1].actual==0 and state.periods[1].cost==0 and same_accounts(tight),"余额不足不透支")
	done("governance_budget")
