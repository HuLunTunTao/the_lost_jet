extends "res://scripts/test/governance_test_kit.gd"

func _run() -> void:
	_offices()
	_influence()
	_conquest()
	_salaries()
	done("governance_office")

func _offices() -> void:
	var s := UniverseState.create_new()
	var g := s.governance
	var gov: GovernmentState = g.governments[&"qiming_civil"]
	check(gov.leader == &"administration_qiming_civil" and s.people.has(String(gov.leader)),
		"政府首脑是真实角色")
	check(g.office_holder(s,&"qiming_civil",&"military") == null,"初始负责人岗位空缺")
	check(g.influence_of(s,&"qiming_hub",&"qiming_civil") == 20,"行政基础影响力")
	var applicant_id := "office_applicant_0"
	var applicant: PersonState = s.people[applicant_id]
	check(g.office_candidates(s,&"public").has(applicant_id),"公共招聘候选")
	var denied := g.appoint_office(s,&"player",&"qiming_civil",&"military",applicant_id,&"public",&"treasury")
	check(not denied.ok,"非首脑不能任命")
	var result := g.appoint_office(s,gov.leader,&"qiming_civil",&"military",applicant_id,&"public",&"treasury")
	check(result.ok and g.office_holder(s,&"qiming_civil",&"military").id == applicant_id,"公共招聘任命")
	check(applicant.job == "军事负责人","负责人岗位写入")
	check(not g.appoint_office(s,gov.leader,&"qiming_civil",&"economy",applicant_id,&"public",&"treasury").ok,
		"同一人不能同时占两岗")
	var expected := 20 + floori(float(applicant.military_skill) / 5.0)
	check(g.influence_of(s,&"qiming_hub",&"qiming_civil") == expected,"军事负责人改变影响力")
	check(g.dismiss_office(s,gov.leader,&"qiming_civil",&"military").ok and g.office_holder(s,&"qiming_civil",&"military") == null,
		"撤任负责人")
	check(g.influence_of(s,&"qiming_hub",&"qiming_civil") == 20,"撤任后影响力回落")
	check(applicant.job == "待聘" and g.office_candidates(s,&"retainer").has(applicant_id),
		"曾任职者成为可用的门客候选")
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"military",applicant_id,&"retainer",&"personal").ok,
		"任命门客")
	check(g.office(s,&"qiming_civil",&"military").source == &"retainer","保存招募来源")
	check(g.office(s,&"qiming_civil",&"military").payer == &"personal","保存薪水来源")
	var invited := "lingyin"
	check(g.office_candidates(s,&"invite").has(invited),"可邀请在野 NPC")
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"economy",invited,&"invite",&"treasury").ok,
		"邀请 NPC 任经济负责人")
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"administration","office_applicant_2",&"public",&"treasury").ok,
		"行政负责人任命")
	check(g.government_influence(s,&"qiming_civil") == 64,"军事、经济、行政负责人加成累加")
	var multi := UniverseState.create_new()
	var mg := multi.governance
	mg.governments[&"qiming_civil"].leader = &"player"
	check(mg.can_manage(multi,mg.region(&"qiming_hub")) and mg.can_manage(multi,mg.region(&"twin_tide")),
		"同一政府可管理多个辖区")
	check(not mg.can_manage(multi,mg.region(&"red_iron_belt")),"政府不能越权管理他国辖区")

func _influence() -> void:
	var s := UniverseState.create_new()
	var g := s.governance
	check(g.influence_of(s,&"shattered_rim",&"shattered_freeport") == 20,
		"企业治权同样拥有基础影响力")
	var company := charter_company(s,"影响运输")
	var cash := s.ledger.cash(company)
	var result := g.project_influence(s,company,&"qiming_hub",10)
	check(result.ok and s.ledger.cash(company) == cash - 50,"企业投射影响力按点数付费")
	check(g.influence_of(s,&"qiming_hub",company) == 10,"企业影响力可投射到非辖区")
	var contents := g.influence_table(s,&"qiming_hub")
	check(not contents.is_empty() and contents[0]["id"] == &"qiming_civil" and contents.back()["id"] == company,
		"影响力榜按分数排序")
	var capital: RegionalState = g.region(g.governments[&"iron_civil"].capital)
	var before := s.ledger.cash(capital.treasury)
	result = g.project_influence(s,&"iron_civil",&"twin_tide",4)
	check(result.ok and s.ledger.cash(capital.treasury) == before - 20,"政府从首府金库投射影响力")
	check(g.influence_of(s,&"twin_tide",&"iron_civil") == 4,"政府也可对外投射")
	check(not g.project_influence(s,company,&"qiming_hub",0).ok,"非法影响力点数被拒绝")

func _conquest() -> void:
	var s := UniverseState.create_new()
	var g := s.governance
	var company := charter_company(s,"远征运输")
	var target := &"qiming_hub"
	var republic: GovernmentState = g.governments[&"qiming_civil"]
	var quote := g.conquest_quote(s,company,target)
	check(quote.ok and quote.required == 35 and quote.defense == 20,"基础防御决定接管门槛")
	check(g.appoint_office(s,republic.leader,&"qiming_civil",&"military","office_applicant_0",&"public",&"treasury").ok,
		"防守方任命军事负责人")
	check(g.influence_of(s,target,&"qiming_civil") == 35,"防务负责人提高防守影响力")
	quote = g.conquest_quote(s,company,target)
	check(quote.required == 50,"防务提高增加占领所需影响力")
	check(g.project_influence(s,company,target,35).ok,"企业投射足以试探的影响力")
	var failed := g.occupy(s,company,target)
	check(not failed.ok and g.region(target).holder == &"qiming_civil","影响力不足不能占领")
	check(g.project_influence(s,company,target,15).ok,"补足占领影响力")
	var port := s.get_station_operator(&"qiming_station")
	var cash := s.ledger.cash(company)
	var result := g.occupy(s,company,target)
	check(result.ok and s.ledger.cash(company) == cash - g.CONQUEST_COST,"占领支付行动费用")
	var r := g.region(target)
	check(r.holder == company and r.kind == RegionalState.Authority.ENTERPRISE,"强制接管成为企业治权")
	check(r.authority_source == &"conquest" and not r.recognized and r.deadline == -1,
		"占领是未获承认的长期事实治权")
	check(r.share_bps == GovernanceService.SHARE and g.can_manage(s,r),
		"占领后企业可管理并取得治理分成")
	check(s.get_station_operator(&"qiming_station") == port,"占领不改变站点运营公司")
	check(g.quote_sale(s,target,1200).share == 14,"占领区沿用企业分成结算")

func _salaries() -> void:
	var s := UniverseState.create_new()
	var g := s.governance
	var gov: GovernmentState = g.governments[&"qiming_civil"]
	var treasury := g.region(gov.capital).treasury
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"military","office_applicant_0",&"public",&"treasury").ok,
		"政府支付薪水任命")
	advance(s,1)
	check(_has_entry(s,treasury,"政府负责人薪酬",20),"政府金库按周期支付薪水")
	check(g.dismiss_office(s,gov.leader,&"qiming_civil",&"military").ok,"卸任前")
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"military","office_applicant_0",&"retainer",&"personal").ok,
		"个人支付薪水任命")
	var before := s.credits
	advance(s,1)
	check(_has_entry(s,"player","政府负责人薪酬",20) and s.credits < before,
		"个人账户支付门客薪水")
	check(g.dismiss_office(s,gov.leader,&"qiming_civil",&"military").ok,"改由金库支付前卸任")
	check(g.appoint_office(s,gov.leader,&"qiming_civil",&"military","office_applicant_0",&"retainer",&"treasury").ok,
		"改由金库支付薪水")
	s.ledger.external(treasury,-s.ledger.cash(treasury),"测试清空")
	g._pay_offices(s)
	check(g.office_holder(s,&"qiming_civil",&"military") == null,"欠薪自动解除负责人")
	check(s.people["office_applicant_0"].job == "待聘","欠薪后负责人回到待聘")

func _has_entry(s: UniverseState, account: String, reason: String, amount: int) -> bool:
	for entry in s.ledger.history.get(account,[]):
		if entry.reason == reason and int(entry.amount) == amount:
			return true
	return false
