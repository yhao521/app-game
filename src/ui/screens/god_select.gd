extends Control
## 主神选择界面。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("menu")

	var root_v := UIKit.vbox(16)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	# 顶栏
	var top := UIKit.hbox(16)
	root_v.add_child(top)
	var back_btn := UIKit.button("返回", Color("#465184"), UIKit.TEXT, 30, 76)
	back_btn.custom_minimum_size = Vector2(150, 76)
	back_btn.pressed.connect(func(): SceneRouter.goto("main_menu"))
	top.add_child(back_btn)
	top.add_child(UIKit.expander())
	top.add_child(UIKit.label("选择你的主神", 44, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	top.add_child(UIKit.expander())
	var placeholder := Control.new()
	placeholder.custom_minimum_size = Vector2(150, 10)
	top.add_child(placeholder)

	if SaveManager.has_run():
		var warn := UIKit.wrap_label("提示：当前有未完成的试炼，开始新的试炼将覆盖原有进度。", 24, UIKit.ORANGE, 0.0, HORIZONTAL_ALIGNMENT_CENTER)
		root_v.add_child(warn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root_v.add_child(scroll)

	var list := UIKit.vbox(24)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	for god_id in GameData.god_order:
		list.add_child(_build_god_card(GameData.get_god(god_id)))


func _build_god_card(god: Dictionary) -> Control:
	var color := UIKit.god_color(god.id)
	var p := UIKit.panel(UIKit.PANEL.lerp(color, 0.16), 32, color, 26, 22)
	var v := UIKit.vbox(14)
	p.add_child(v)

	# 头部：徽记 + 名字 + 简介
	var head := UIKit.hbox(22)
	v.add_child(head)
	head.add_child(UIKit.emblem(str(god.emblem), color, 136, 70))
	var info := UIKit.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(info)
	var name_row := UIKit.hbox(14)
	info.add_child(name_row)
	name_row.add_child(UIKit.label(str(god.name), 56, UIKit.TEXT))
	name_row.add_child(UIKit.label(str(god.title), 28, UIKit.GOLD))
	var hp_badge := UIKit.badge("生命 %d" % int(god.hp), color.darkened(0.2), UIKit.TEXT, 24, 16, 6)
	hp_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_row.add_child(hp_badge)
	info.add_child(UIKit.wrap_label(str(god.desc), 26, UIKit.TEXT_DIM))

	# 觉醒技
	var awk: Dictionary = god.awakening
	var awk_panel := UIKit.panel(Color(0, 0, 0, 0.22), 22, color.lightened(0.25), 16, 12)
	v.add_child(awk_panel)
	var awk_row := UIKit.hbox(16)
	awk_panel.add_child(awk_row)
	awk_row.add_child(UIKit.emblem(str(awk.get("emblem", "觉")), UIKit.GOLD, 76, 38, UIKit.DARK_TEXT))
	var awk_info := UIKit.vbox(2)
	awk_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	awk_row.add_child(awk_info)
	awk_info.add_child(UIKit.label("觉醒技 · %s" % str(awk.name), 30, UIKit.GOLD))
	awk_info.add_child(UIKit.wrap_label(str(awk.desc), 24, UIKit.TEXT))

	# 初始牌组
	var deck_row := UIKit.hbox(8)
	v.add_child(deck_row)
	deck_row.add_child(UIKit.label("初始牌组：", 24, UIKit.TEXT_DIM))
	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 8)
	flow.add_theme_constant_override("v_separation", 6)
	deck_row.add_child(flow)
	for cid in god.starter_deck:
		var card: Dictionary = GameData.get_card(str(cid))
		if card.is_empty():
			continue
		flow.add_child(UIKit.badge(str(card.get("short_name", card.name)), color.darkened(0.25), UIKit.TEXT, 21, 12, 4))

	# 选择按钮
	var btn_bg := color.lightened(0.1)
	var btn_fg := UIKit.DARK_TEXT if color.get_luminance() > 0.45 else UIKit.TEXT
	var btn := UIKit.button("以 %s 出战" % str(god.name), btn_bg, btn_fg, 38, 100)
	btn.pressed.connect(func(): _on_select(str(god.id)))
	v.add_child(btn)
	return p


func _on_select(god_id: String) -> void:
	if RunManager.new_run(god_id):
		SceneRouter.goto("map")
