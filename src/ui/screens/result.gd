extends Control
## 试炼结算界面：胜利通关或失败总结。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("menu")
	if RunManager.last_result.is_empty():
		SceneRouter.goto("main_menu")
		return

	var res: Dictionary = RunManager.last_result
	var victory := bool(res.get("victory", false))
	var god: Dictionary = GameData.get_god(str(res.get("god_id", "")))
	var accent := UIKit.GOLD if victory else UIKit.RED

	var root_v := UIKit.vbox(18)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	root_v.add_child(UIKit.expander())

	if victory:
		root_v.add_child(UIKit.emblem("胜", UIKit.GOLD, 210, 104, UIKit.DARK_TEXT))
	else:
		root_v.add_child(UIKit.emblem("败", Color("#8e2f3f"), 210, 104, UIKit.TEXT))

	root_v.add_child(UIKit.label("通 关 成 功" if victory else "试 炼 失 败", 80 if victory else 68, accent, HORIZONTAL_ALIGNMENT_CENTER))
	var sub_text := "混沌魔像轰然倒下，众神擂台迎来了新的传说！" if victory else str(res.get("reason", "主神倒下了"))
	root_v.add_child(UIKit.wrap_label(sub_text, 32, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER))

	# 主神与进度
	var main_panel := UIKit.panel(UIKit.PANEL.lerp(UIKit.god_color(str(res.get("god_id", ""))), 0.18), 32, accent.darkened(0.15), 26, 22)
	root_v.add_child(main_panel)
	var pv := UIKit.vbox(14)
	main_panel.add_child(pv)

	var god_row := UIKit.hbox(18)
	god_row.alignment = BoxContainer.ALIGNMENT_CENTER
	god_row.add_child(UIKit.emblem(str(god.get("emblem", "?")), UIKit.god_color(str(god.get("id", ""))), 96, 48))
	var god_v := UIKit.vbox(2)
	god_row.add_child(god_v)
	god_v.add_child(UIKit.label("%s · %s" % [god.get("name", "主神"), god.get("title", "")], 40, UIKit.TEXT))
	god_v.add_child(UIKit.label("抵达第 %d / %d 层" % [int(res.get("layer_reached", 0)), int(res.get("max_layer", 8))], 28, accent))
	pv.add_child(god_row)

	pv.add_child(UIKit.hline())

	var stats: Dictionary = res.get("stats", {})
	var rows := [
		["击败敌人", "%d" % int(stats.get("battles_won", 0))],
		["击败精英", "%d" % int(stats.get("elite_won", 0))],
		["累计造成伤害", "%d" % int(stats.get("damage_dealt", 0))],
		["牌组张数", "%d" % int(res.get("deck_size", 0))],
		["持有遗物", "%d" % res.get("relics", []).size()],
		["剩余金币", "%d" % int(res.get("gold", 0))],
	]
	for row in rows:
		var line := UIKit.hbox(10)
		line.add_child(UIKit.label(row[0], 28, UIKit.TEXT_DIM))
		line.add_child(UIKit.expander())
		line.add_child(UIKit.label(row[1], 30, UIKit.TEXT))
		pv.add_child(line)

	root_v.add_child(UIKit.expander())

	var again_btn := UIKit.button("再来一局", UIKit.GOLD, UIKit.DARK_TEXT, 40, 108)
	again_btn.pressed.connect(func(): SceneRouter.goto("god_select"))
	root_v.add_child(again_btn)

	var menu_btn := UIKit.button("返回主菜单", Color("#465184"), UIKit.TEXT, 34, 96)
	menu_btn.pressed.connect(func(): SceneRouter.goto("main_menu"))
	root_v.add_child(menu_btn)
