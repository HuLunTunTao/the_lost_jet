extends "res://scripts/test/enterprise_checks.gd"

func _run() -> void:
	var s := KnowledgeFixtures.long_text()
	var kb := s.knowledge()
	for a: KnowledgeArticle in KnowledgeService.ARTICLES.articles:
		var r := kb.entry(a.key)
		check(not r.is_empty() and r.sections.size()>=2,"正式文章及章节 "+a.key)
		for k in a.notes.references: check(kb.can_open(k),"有效关联 "+k)
	check(kb.search("聚变电池").has("commodity/fusion_cell"),"中文检索")
	check(kb.entry("planet/qiming_hub/long_example").sections[0].body.length()>=1000,"长文夹具")
	var old_builds := kb.builds
	s.market_changed.emit()
	kb.entry("commodity/fusion_cell")
	check(kb.builds==old_builds,"普通市场变化不重建全文索引")
	done("knowledge_content")
