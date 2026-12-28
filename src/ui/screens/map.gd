extends Control
## 试炼地图界面：展示 8 层节点，选择当前层要挑战的节点。

const NODE_META := {
	"battle": {"label": "战斗", "emblem": "战", "color": Color("#ff9d47")},
	"elite": {"label": "精英", "emblem": "精", "color": Color("#b388ff")},
	"event": {"label": "奇遇", "emblem": "遇", "color": Color("#5aa9ff")},
	"shop": {"label": "商店", "emblem": "商", "color": Color("#ffc94a")},
	"rest": {"label": "休整", "emblem": "营", "color": Color("#4fd6a3")},
	"boss": {"label": "首领", "emblem": "混", "color": Color("#ff5f6d")},
}


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("map")
	if not RunManager.has_run():
		SceneRouter.goto("main_menu")
		return

	var run: RunState = RunManager.run
	var god: Dictionary = run.get_god_def()
	var color := UIKit.god_color(run.god_id)

	var root_v := UIKit.vbox(14)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	# ---- 顶部状态栏 ----
	var status_panel := UIKit.panel(UIKit.PANEL.lerp(color, 0.12), 30, color.darkened(0.1), 22, 18)
	root_v.add_child(status_panel)
	var status_v := UIKit.vbox(12)
	status_panel.add_child(status_v)

	var row1 := UIKit.hbox(16)
	status_v.add_child(row1)
	row1.add_child(UIKit.emblem(str(god.emblem), color, 84, 42))
	var hp_box := UIKit.vbox(6)
	hp_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(hp_box)
	var hp_top := UIKit.hbox(8)
	hp_box.add_child(hp_top)
	hp_top.add_child(UIKit.label("%s · %s" % [god.name, god.title], 30, UIKit.TEXT))
	hp_top.add_child(UIKit.expander())
	hp_top.add_child(UIKit.label("生命 %d/%d" % [run.hp, run.max_hp], 26, UIKit.GREEN))
	var hp_bar := UIKit.bar(UIKit.GREEN, 24)
	hp_bar.max_value = run.max_hp
	hp_bar.value = run.hp
	hp_box.add_child(hp_bar)

	var gold_chip := UIKit.panel(Color(0, 0, 0, 0.28), 22, Color(1, 1, 1, 0.08), 16, 10)
	var gold_v := UIKit.vbox(0)
	gold_chip.add_child(gold_v)
	gold_v.add_child(UIKit.label("金币", 20, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	gold_v.add_child(UIKit.label(str(run.gold), 34, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	row1.add_child(gold_chip)

	var deck_btn := UIKit.button("牌组\n%d 张" % run.deck.size(), Color("#465184"), UIKit.TEXT, 26, 96)
	deck_btn.custom_minimum_size = Vector2(150, 96)
	deck_btn.pressed.connect(func(): _open_deck())
	row1.add_child(deck_btn)

	# 遗物区（自动换行，最多 10 件）
	status_v.add_child(UIKit.hline())
	var relic_wrap := UIKit.vbox(6)
	status_v.add_child(relic_wrap)
	relic_wrap.add_child(UIKit.label("遗物", 22, UIKit.TEXT_DIM))
	if run.relics.is_empty():
		relic_wrap.add_child(UIKit.label("暂无（击败精英或探索奇遇可获得）", 22, Color("#7d86b5")))
	else:
		var relic_row := HFlowContainer.new()
		relic_row.add_theme_constant_override("h_separation", 8)
		relic_row.add_theme_constant_override("v_separation", 6)
		relic_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		relic_wrap.add_child(relic_row)
		for rid in run.relics:
			var relic: Dictionary = GameData.get_relic(str(rid))
			if relic.is_empty():
				continue
			relic_row.add_child(UIKit.badge("%s %s" % [relic.emblem, relic.name], Color("#3b3f7a"), UIKit.GOLD, 21, 10, 4))

	# ---- 标题 ----
	var title_row := UIKit.hbox(10)
	root_v.add_child(title_row)
	title_row.add_child(UIKit.label(str(GameData.chapter.get("name", "试炼")), 38, UIKit.GOLD))
	title_row.add_child(UIKit.expander())
	var layer_no: int = mini(run.layer_index + 1, 8)
	title_row.add_child(UIKit.label("第 %d / 8 层" % layer_no, 28, UIKit.TEXT_DIM))

	# ---- 地图层 ----
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_v.add_child(scroll)

	var layers_box := UIKit.vbox(10)
	layers_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(layers_box)

	var boss_templates: Array = run.map_layers[7] if run.map_layers.size() > 7 else []
	for layer_idx in range(run.map_layers.size()):
		var layer_nodes: Array = run.map_layers[layer_idx]
		layers_box.add_child(_build_layer_row(layer_idx, layer_nodes, run.layer_index, boss_templates, run))

	# 滚动到当前层
	await get_tree().process_frame
	var target_scroll: float = clampf(float(run.layer_index) * 142.0 - 200.0, 0.0, 1e9)
	scroll.scroll_vertical = int(target_scroll)

	# ---- 底部 ----
	root_v.add_child(UIKit.label("进度已自动保存 · 退出后可随时继续", 22, Color("#7d86b5"), HORIZONTAL_ALIGNMENT_CENTER))
	var menu_btn := UIKit.button("保存并返回主菜单", Color("#343c68"), UIKit.TEXT, 28, 76)
	menu_btn.pressed.connect(func(): SceneRouter.goto("main_menu"))
	root_v.add_child(menu_btn)


func _build_layer_row(layer_idx: int, nodes: Array, current_idx: int, _boss_templates: Array, _run: RunState) -> Control:
	var row := UIKit.hbox(14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	# 层数标记
	var layer_badge := UIKit.badge("%d" % (layer_idx + 1), Color("#2a3160"), UIKit.TEXT_DIM, 24, 14, 10)
	layer_badge.custom_minimum_size = Vector2(56, 56)
	layer_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(layer_badge)

	for node in nodes:
		var ntype := str(node.get("type", "battle"))
		var meta: Dictionary = NODE_META.get(ntype, NODE_META.battle)
		var col: Color = meta.color
		var title := str(node.get("title", meta.label))
		var is_current := layer_idx == current_idx
		var is_passed := layer_idx < current_idx
		var btn: Button
		if is_current:
			btn = UIKit.button("", col.darkened(0.12), UIKit.TEXT, 30, 104)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			btn = UIKit.button("", Color("#2b3158") if not is_passed else Color("#232746"), UIKit.TEXT_DIM if not is_passed else Color("#8f97bf"), 28, 104)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.disabled = true
		# 自定义内容
		btn.text = ""
		var content := UIKit.hbox(12)
		content.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.offset_left = 16
		content.offset_right = -16
		content.alignment = BoxContainer.ALIGNMENT_CENTER
		btn.add_child(content)
		var em_col: Color = col if (is_current or is_passed) else Color("#4a5285")
		content.add_child(UIKit.emblem(str(meta.emblem), em_col, 62, 30, UIKit.TEXT if is_current else UIKit.TEXT_DIM))
		var texts := UIKit.vbox(0)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		texts.alignment = BoxContainer.ALIGNMENT_CENTER
		content.add_child(texts)
		texts.add_child(UIKit.label(title, 30 if is_current else 27, UIKit.TEXT if is_current else (UIKit.TEXT_DIM if not is_passed else Color("#8f97bf"))))
		var sub := str(meta.label)
		if is_passed:
			sub = "已通过"
		elif not is_current:
			sub = "未解锁"
		texts.add_child(UIKit.label(sub, 21, col if is_current else Color("#6f78a8")))
		if ntype == "boss":
			var boss_badge := UIKit.badge("BOSS", UIKit.RED, UIKit.TEXT, 20, 10, 4)
			boss_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			content.add_child(boss_badge)
		if is_current:
			var go := UIKit.label("出发 ›", 26, UIKit.DARK_TEXT if col.get_luminance() > 0.55 else UIKit.TEXT)
			go.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			content.add_child(go)
			var node_id := str(node.get("id", ""))
			var node_type := ntype
			btn.pressed.connect(func(): _on_node_pressed(node_id, node_type))
		row.add_child(btn)
	return row


func _on_node_pressed(node_id: String, _node_type: String) -> void:
	if RunManager.select_node(node_id):
		SceneRouter.goto(RunManager.node_scene(str(RunManager.run.pending_node.get("type", ""))))


func _open_deck() -> void:
	if not RunManager.has_run():
		return
	var run: RunState = RunManager.run
	UIKit.open_deck_popup(self, run.deck, run.relics, "我的牌组（%d 张）" % run.deck.size(), false)
