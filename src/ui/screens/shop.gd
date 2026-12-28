extends Control
## 商店界面：购买卡牌、遗物、恢复生命或移除卡牌，可刷新商品。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("shop")
	if not RunManager.has_run() or RunManager.run.pending_node.is_empty() or RunManager.run.pending_node.get("shop", {}).is_empty():
		SceneRouter.goto("map")
		return
	_render("", UIKit.TEXT_DIM)


func _render(hint: String, hint_color: Color) -> void:
	for c in get_children():
		if not (c is TextureRect):
			c.queue_free()
	var run: RunState = RunManager.run
	var shop: Dictionary = RunManager.shop_state()
	var items: Array = shop.get("items", [])

	var root_v := UIKit.vbox(12)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	# 头部
	var header := UIKit.hbox(12)
	root_v.add_child(header)
	header.add_child(UIKit.emblem("商", UIKit.GOLD, 72, 36, UIKit.DARK_TEXT))
	header.add_child(UIKit.label("云游商栈", 44, UIKit.GOLD))
	header.add_child(UIKit.expander())
	header.add_child(UIKit.badge("金币 %d" % run.gold, Color("#5a4a1e"), UIKit.GOLD, 30, 18, 8))

	var sub_row := UIKit.hbox(10)
	root_v.add_child(sub_row)
	sub_row.add_child(UIKit.label("生命 %d/%d" % [run.hp, run.max_hp], 24, UIKit.GREEN))
	sub_row.add_child(UIKit.expander())
	var free_left := int(shop.get("free_refresh_left", 0))
	if free_left > 0:
		sub_row.add_child(UIKit.label("神谕卷轴：剩余 %d 次免费刷新" % free_left, 24, UIKit.PURPLE))

	if hint != "":
		var hint_label := UIKit.wrap_label(hint, 26, hint_color, 0.0, HORIZONTAL_ALIGNMENT_CENTER)
		root_v.add_child(hint_label)

	# 商品滚动区
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_v.add_child(scroll)
	var body := UIKit.vbox(16)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	# 卡牌商品
	var card_entries: Array = []
	var relic_entries: Array = []
	var service_entries: Array = []
	for i in range(items.size()):
		var it: Dictionary = items[i]
		if it.kind == "card" and not bool(it.get("sold", false)):
			card_entries.append(i)
		elif it.kind == "relic" and not bool(it.get("sold", false)):
			relic_entries.append(i)
		elif it.kind == "heal":
			service_entries.append(i)
		elif it.kind == "remove":
			service_entries.append(i)

	if not card_entries.is_empty():
		body.add_child(UIKit.label("卡牌", 32, UIKit.GOLD))
		var card_row := UIKit.hbox(16)
		card_row.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(card_row)
		for idx in card_entries:
			var it: Dictionary = items[idx]
			var cid := str(it.card_id)
			var card: Dictionary = GameData.get_card(cid)
			var col := UIKit.vbox(8)
			col.alignment = BoxContainer.ALIGNMENT_CENTER
			card_row.add_child(col)
			var cw := UIKit.card_widget(card, Vector2(318, 440), true)
			cw.mouse_filter = Control.MOUSE_FILTER_STOP
			cw.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
			var buy_idx: int = idx
			cw.gui_input.connect(func(event: InputEvent):
				if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					_buy(buy_idx)
			)
			col.add_child(cw)
			var price := int(it.price)
			var affordable := run.gold >= price
			var buy_btn := UIKit.button("%d 金币%s" % [price, "" if affordable else "（金币不足）"], UIKit.GREEN if affordable else Color("#3a4270"), UIKit.DARK_TEXT if affordable else UIKit.TEXT_DIM, 28, 82)
			buy_btn.custom_minimum_size.x = 300
			buy_btn.pressed.connect(func(): _buy(buy_idx))
			col.add_child(buy_btn)

	if not relic_entries.is_empty():
		body.add_child(UIKit.label("遗物", 32, UIKit.GOLD))
		var relic_row := UIKit.hbox(16)
		relic_row.alignment = BoxContainer.ALIGNMENT_CENTER
		body.add_child(relic_row)
		for idx in relic_entries:
			var it: Dictionary = items[idx]
			var relic: Dictionary = GameData.get_relic(str(it.relic_id))
			var col2 := UIKit.vbox(8)
			col2.alignment = BoxContainer.ALIGNMENT_CENTER
			relic_row.add_child(col2)
			var rw := _relic_widget(relic, Vector2(380, 280))
			col2.add_child(rw)
			var price2 := int(it.price)
			var affordable2 := run.gold >= price2
			var buy_btn2 := UIKit.button("%d 金币%s" % [price2, "" if affordable2 else "（金币不足）"], UIKit.GREEN if affordable2 else Color("#3a4270"), UIKit.DARK_TEXT if affordable2 else UIKit.TEXT_DIM, 28, 82)
			buy_btn2.custom_minimum_size.x = 360
			var buy_idx2: int = idx
			buy_btn2.pressed.connect(func(): _buy(buy_idx2))
			col2.add_child(buy_btn2)

	# 服务
	var heal_idx := -1
	var remove_idx := -1
	for idx in service_entries:
		if items[idx].kind == "heal" and not bool(items[idx].get("sold", false)):
			heal_idx = idx
		elif items[idx].kind == "remove" and not bool(items[idx].get("sold", false)):
			remove_idx = idx
	if heal_idx >= 0 or remove_idx >= 0:
		body.add_child(UIKit.label("服务", 32, UIKit.GOLD))
		if heal_idx >= 0:
			var hit: Dictionary = items[heal_idx]
			var pct := int(round(float(hit.get("percent", 0.25)) * 100.0))
			var amount: int = mini(run.max_hp - run.hp, int(ceil(run.max_hp * float(hit.get("percent", 0.25)))))
			var affordable3 := run.gold >= int(hit.price) and amount > 0
			var heal_btn := UIKit.button("神泉药浴：恢复 %d 点生命  ·  %d 金币" % [amount if amount > 0 else 0, int(hit.price)], Color("#2f8f6d") if affordable3 else Color("#3a4270"), UIKit.TEXT, 28, 88)
			var hi: int = heal_idx
			heal_btn.pressed.connect(func(): _buy(hi))
			body.add_child(heal_btn)
		if remove_idx >= 0:
			var rit: Dictionary = items[remove_idx]
			var affordable4 := run.gold >= int(rit.price)
			var remove_btn := UIKit.button("净化祭坛：从牌组移除一张牌  ·  %d 金币" % int(rit.price), Color("#7a4fb0") if affordable4 else Color("#3a4270"), UIKit.TEXT, 28, 88)
			var ri: int = remove_idx
			remove_btn.pressed.connect(func(): _on_remove_pressed(ri))
			body.add_child(remove_btn)

	# 底部按钮
	var bottom := UIKit.hbox(14)
	root_v.add_child(bottom)
	var refresh_cost := 0 if free_left > 0 else int(GameData.balance.shop.refresh_cost)
	var refresh_btn := UIKit.button("免费刷新" if refresh_cost == 0 else "刷新商品（%d 金币）" % refresh_cost, Color("#4b5db8"), UIKit.TEXT, 30, 90)
	refresh_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	refresh_btn.pressed.connect(_on_refresh)
	bottom.add_child(refresh_btn)
	var leave_btn := UIKit.button("离开商店", UIKit.GOLD, UIKit.DARK_TEXT, 32, 90)
	leave_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	leave_btn.pressed.connect(_on_leave)
	bottom.add_child(leave_btn)


func _relic_widget(relic: Dictionary, card_size: Vector2) -> PanelContainer:
	var rarity_col := UIKit.rarity_color(str(relic.get("rarity", "common")))
	var p := UIKit.panel(UIKit.PANEL.lerp(Color("#6b4bb8"), 0.22), 26, rarity_col, 16, 14)
	p.custom_minimum_size = card_size
	var v := UIKit.vbox(8)
	p.add_child(v)
	v.add_child(UIKit.emblem(str(relic.get("emblem", "?")), Color("#6b4bb8"), 84, 42))
	v.add_child(UIKit.label(str(relic.get("name", "")), 30, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.wrap_label(str(relic.get("desc", "")), 22, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	return p


func _buy(index: int) -> void:
	var res: Dictionary = RunManager.shop_buy(index)
	_render(str(res.get("message", "")), UIKit.GREEN if bool(res.get("ok", false)) else UIKit.RED)


func _on_remove_pressed(index: int) -> void:
	var items: Array = RunManager.shop_state().get("items", [])
	if index < 0 or index >= items.size():
		return
	var price := int(items[index].price)
	if RunManager.run.gold < price:
		_render("金币不足（移除需要 %d 金币）" % price, UIKit.RED)
		return
	if RunManager.run.deck.size() <= 1:
		_render("牌组至少需要保留 1 张卡牌", UIKit.RED)
		return
	var run: RunState = RunManager.run
	UIKit.open_deck_popup(self, run.deck, run.relics, "选择要移除的卡牌（%d 金币）" % price, true, func(deck_idx: int):
		var res: Dictionary = RunManager.shop_remove_card(deck_idx)
		_render(str(res.get("message", "")), UIKit.GREEN if bool(res.get("ok", false)) else UIKit.RED)
	)


func _on_refresh() -> void:
	var res: Dictionary = RunManager.shop_refresh()
	_render(str(res.get("message", "")), UIKit.GREEN if bool(res.get("ok", false)) else UIKit.RED)


func _on_leave() -> void:
	RunManager.shop_leave()
	SceneRouter.goto("map")
