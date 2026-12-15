class_name SocialPanel
extends SpaceNetPage

signal finance_requested(company: StringName, show_graph: bool)

const PAGE_SIZE := 8
const SEARCH_BUDGET_USEC := 1500
var _posts: Array[Dictionary] = []
var _generation := 0
var _searching := false
var _max_batch_usec := 0
var _matches: Array[Dictionary] = []
var _page_index := 0
var _search_box: LineEdit
var _previous: Button
var _next: Button
var _count: Label
var _first_news: Dictionary = {}
var _update: Button

func _ready() -> void:
	add_theme_constant_override("separation", 14)
	var heading := _row(self)
	_label(heading, "星际社交圈   /   实时热搜", GOLD, 28)
	_search_box = _search(heading, "搜标题、评论、公司或代码", _filter)
	_search_box.text_changed.connect(_cancel_search)
	_previous = _button(heading, "上一页", _turn.bind(-1))
	_count = _label(heading, "", MINT, 18)
	_count.size_flags_horizontal = SIZE_SHRINK_CENTER
	_count.custom_minimum_size.x = 170
	_count.autowrap_mode = TextServer.AUTOWRAP_OFF
	_next = _button(heading, "下一页", _turn.bind(1))
	_update = _button(heading, "回到最新", _latest)
	_update.grab_focus()
	_build_scroller()
	state.news_changed.connect(_on_news, CONNECT_DEFERRED)
	_latest()

func _on_news() -> void:
	if not is_inside_tree() or is_same(_first_news, state.news_feed[0]):
		return
	# 阅读历史消息时保留原来的位置，不把新帖强插在焦点之前。
	if _page_index > 0 or scroller.scroll_vertical > 0 or not _search_box.text.is_empty():
		_update.text = "有新动态 · 查看"
	else:
		_latest()

func _latest() -> void:
	_update.text = "回到最新"
	_posts = state.news_feed.duplicate()
	_first_news = _posts[0]
	_filter()

func _cancel_search(_text: String) -> void:
	_generation += 1
	_searching = false
	_count.text = "等待搜索…"
	_previous.disabled = true
	_next.disabled = true

func _filter() -> void:
	_generation += 1
	var generation := _generation
	var query := _search_box.text.strip_edges()
	_max_batch_usec = 0
	if query.is_empty():
		_matches = _posts
	else:
		_searching = true
		_count.text = "搜索中…"
		_previous.disabled = true
		_next.disabled = true
		var found: Array[Dictionary] = []
		var started := Time.get_ticks_usec()
		for post in _posts:
			var company: StringName = post.get("company", &"")
			var text := "%s %s %s %s %s %s" % [post.tag, post.title, post.detail, post.get("comment", ""),
				state.equity.title(company), StockExchange.SYMBOL.get(company, "")]
			if text.containsn(query):
				found.append(post)
			var elapsed := Time.get_ticks_usec() - started
			if elapsed >= SEARCH_BUDGET_USEC:
				_max_batch_usec = maxi(_max_batch_usec, elapsed)
				# 只发布完整结果。换页、切应用或输入新关键词时废弃旧任务。
				await get_tree().process_frame
				if not is_inside_tree() or is_queued_for_deletion() or generation != _generation:
					return
				started = Time.get_ticks_usec()
		_max_batch_usec = maxi(_max_batch_usec, Time.get_ticks_usec() - started)
		_matches = found
	_searching = false
	_page_index = 0
	_turn(0)

func _turn(step: int) -> void:
	var pages := maxi(1, ceili(float(_matches.size()) / PAGE_SIZE))
	_page_index = clampi(_page_index + step, 0, pages - 1)
	_previous.disabled = _page_index == 0
	_next.disabled = _page_index == pages - 1
	_count.text = "%d / %d  ·  %d 条" % [_page_index + 1, pages, _matches.size()]
	_clear()
	scroller.scroll_vertical = 0
	if _matches.is_empty():
		_label(page, "没有匹配的动态，试试公司名称或股票代码。", MUTED)
	var start := _page_index * PAGE_SIZE
	for post in _matches.slice(start, start + PAGE_SIZE):
		var card := _card(page, "%s   /   %s" % [post.tag, post.title])
		_label(card, post.detail)
		if post.has("comment"):
			_label(card, post.comment, MINT, 19)
		if post.has("company") and state.equity.visible(post.company):
			var links := _row(card)
			_button(links, "查看 " + state.equity.title(post.company), _link.bind(post.company, true))
			for id in StockExchange.BASE:
				if post.company == id or state.equity.exposure(post.company).weights.has(id):
					_button(links, StockExchange.SYMBOL[id] + " 行情 →", _link.bind(id, false))

func _link(id: StringName, show_graph: bool) -> void:
	finance_requested.emit(id, show_graph)
