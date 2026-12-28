extends Control
## 战斗奖励界面：展示金币，卡牌三选一，精英战额外遗物三选一，Boss 战后通关。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("map")
	if not RunManager.has_run():
		SceneRouter.goto("main_menu")
		return
	if RunManager.run.pending_reward.is_empty():
		SceneRouter.goto(RunManager.resolve_entry_scene())
		return
	_render()


func _render() -> void:
	for c in get_children():
		if not (c is TextureRect):
			c.queue_free()
	var run: RunState = RunManager.run
	var pr: Dictionary = run.pending_reward
	var final := bool(pr.get("final", false))

	var root_v := UIKit.vbox(16)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	if final:
		_render_final(root_v, pr)
		return

	# 标题
	root_v.add_child(UIKit.label("战 斗 胜 利", 52, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	root_v.add_child(UIKit.label(str(pr.get("title", "")), 30, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	var gold_row := UIKit.hbox(10)
	gold_row.alignment = BoxContainer.ALIGNMENT_CENTER
	gold_row.add_child(UIKit.badge("获得金币 +%d" % int(pr.get("gold_gain", 0)), Color("#5a4a1e"), UIKit.GOLD, 30, 20, 8))
	if pr.has("picked_card"):
		gold_row.add_child(UIKit.badge("已选卡牌：%s" % str(GameData.get_card(str(pr.picked_card)).get("name", "")), Color("#24406b"), UIKit.TEXT, 24, 14, 6))
	elif pr.get("skipped_card", false):
		gold_row.add_child(UIKit.badge("已跳过卡牌（+%d 金币）" % int(pr.get("skip_gold", 10)), Color("#333a66"), UIKit.TEXT_DIM, 24, 14, 6))
	if pr.has("picked_relic"):
		gold_row.add_child(UIKit.badge("已选遗物：%s" % str(GameData.get_relic(str(pr.picked_relic)).get("name", "")), Color("#4a2d6b"), UIKit.TEXT, 24, 14, 6))
	elif pr.get("skipped_relic", false):
		gold_row.add_child(UIKit.badge("已放弃遗物", Color("#333a66"), UIKit.TEXT_DIM, 24, 14, 6))
	root_v.add_child(gold_row)

	var choices: Array = pr.get("card_choices", [])
	var relic_choices: Array = pr.get("relic_choices", [])
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_v.add_child(scroll)
	var body := UIKit.vbox(18)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	if not choices.is_empty():
		body.add_child(UIKit.label("选择一张卡牌加入牌组", 32, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		var card_row := UIKit.hbox(14)
		card_row.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(card_row)
		for cid in choices:
			var card: Dictionary = GameData.get_card(str(cid))
			var cw := _clickable(UIKit.card_widget(card, Vector2(318, 452), true))
			var id_str := str(cid)
			cw.gui_input.connect(func(event: InputEvent):
				if _is_left_click(event):
					if RunManager.choose_reward_card(id_str):
						_render()
			)
			card_row.add_child(cw)
		var skip_gold := int(pr.get("skip_gold", 10))
		var skip_btn := UIKit.button("跳过卡牌奖励（改为获得 %d 金币）" % skip_gold, Color("#3a4270"), UIKit.TEXT_DIM, 28, 84)
		skip_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		skip_btn.custom_minimum_size.x = 640
		skip_btn.pressed.connect(func():
			if RunManager.choose_reward_card(""):
				_render()
		)
		body.add_child(skip_btn)

	if not relic_choices.is_empty():
		body.add_child(UIKit.label("选择一件遗物", 32, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		var relic_row := UIKit.hbox(14)
		relic_row.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(relic_row)
		for rid in relic_choices:
			var relic: Dictionary = GameData.get_relic(str(rid))
			var rw := _clickable(_relic_widget(relic, Vector2(318, 300)))
			var r_id := str(rid)
			rw.gui_input.connect(func(event: InputEvent):
				if _is_left_click(event):
					if RunManager.choose_reward_relic(r_id):
						_render()
			)
			relic_row.add_child(rw)
		var skip_relic := UIKit.button("放弃遗物", Color("#3a4270"), UIKit.TEXT_DIM, 28, 84)
		skip_relic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		skip_relic.custom_minimum_size.x = 460
		skip_relic.pressed.connect(func():
			if RunManager.choose_reward_relic(""):
				_render()
		)
		body.add_child(skip_relic)

	if RunManager.reward_done():
		root_v.add_child(UIKit.expander())
		var cont_btn := UIKit.button("继续前进", UIKit.GOLD, UIKit.DARK_TEXT, 40, 108)
		cont_btn.pressed.connect(_on_continue)
		root_v.add_child(cont_btn)


func _render_final(root_v: VBoxContainer, pr: Dictionary) -> void:
	var run: RunState = RunManager.run
	var god: Dictionary = run.get_god_def()
	root_v.add_child(UIKit.expander())
	root_v.add_child(UIKit.emblem("胜", UIKit.GOLD, 200, 100, UIKit.DARK_TEXT))
	root_v.add_child(UIKit.label("通 关 成 功", 72, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	root_v.add_child(UIKit.label("混沌魔像轰然倒下，众神擂台迎来了新的传说！", 32, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	root_v.add_child(UIKit.gap(16))

	var panel := UIKit.panel(UIKit.PANEL.lerp(UIKit.god_color(run.god_id), 0.15), 30, UIKit.GOLD, 28, 24)
	root_v.add_child(panel)
	var v := UIKit.vbox(12)
	panel.add_child(v)
	v.add_child(UIKit.label("出战主神：%s · %s" % [god.name, god.title], 32, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	var stats: Dictionary = run.stats
	var lines := [
		"剩余生命：%d / %d" % [run.hp, run.max_hp],
		"牌组张数：%d    遗物：%d    金币：%d" % [run.deck.size(), run.relics.size(), run.gold],
		"击败敌人：%d    击败精英：%d" % [int(stats.get("battles_won", 0)), int(stats.get("elite_won", 0))],
		"累计造成伤害：%d" % int(stats.get("damage_dealt", 0)),
	]
	for line in lines:
		v.add_child(UIKit.label(line, 28, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	root_v.add_child(UIKit.expander())
	var done_btn := UIKit.button("完成试炼", UIKit.GOLD, UIKit.DARK_TEXT, 42, 112)
	done_btn.pressed.connect(_on_continue)
	root_v.add_child(done_btn)


func _relic_widget(relic: Dictionary, card_size: Vector2) -> PanelContainer:
	var rarity_col := UIKit.rarity_color(str(relic.get("rarity", "common")))
	var p := UIKit.panel(UIKit.PANEL.lerp(Color("#6b4bb8"), 0.22), 26, rarity_col, 16, 14)
	p.custom_minimum_size = card_size
	var v := UIKit.vbox(10)
	p.add_child(v)
	v.add_child(UIKit.emblem(str(relic.get("emblem", "?")), Color("#6b4bb8"), 96, 48))
	v.add_child(UIKit.label(str(relic.get("name", "")), 32, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.label(UIKit.RARITY_NAMES.get(relic.get("rarity", "common"), "普通"), 22, rarity_col, HORIZONTAL_ALIGNMENT_CENTER))
	var desc := UIKit.wrap_label(str(relic.get("desc", "")), 24, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(desc)
	return p


func _clickable(ctrl: Control) -> Control:
	UIKit.ignore_mouse(ctrl)
	ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return ctrl


func _is_left_click(event: InputEvent) -> bool:
	return event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT


func _on_continue() -> void:
	var next_scene := RunManager.claim_reward()
	SceneRouter.goto(next_scene)
