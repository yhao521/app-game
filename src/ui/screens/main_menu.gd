extends Control
## 主菜单：继续试炼 / 新的试炼 / 设置。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("menu")

	var root_v := UIKit.vbox(0)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	root_v.add_child(UIKit.gap(40))

	# 标题区
	var title_box := UIKit.vbox(6)
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	root_v.add_child(title_box)

	var badge_row := UIKit.hbox(18)
	badge_row.alignment = BoxContainer.ALIGNMENT_CENTER
	badge_row.add_child(UIKit.emblem("雷", UIKit.god_color("zeus"), 96, 46))
	var main_badge := UIKit.emblem("擂", Color("#6b3fb8"), 140, 70, UIKit.GOLD)
	badge_row.add_child(main_badge)
	badge_row.add_child(UIKit.emblem("娲", UIKit.god_color("nuwa"), 96, 46))
	title_box.add_child(badge_row)
	title_box.add_child(UIKit.gap(8))
	title_box.add_child(UIKit.label("众神擂台", 104, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	title_box.add_child(UIKit.label("英 雄 牌 局", 46, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	title_box.add_child(UIKit.gap(8))
	title_box.add_child(UIKit.label("三路出牌 · 主神觉醒 · Roguelike 试炼", 28, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))

	root_v.add_child(UIKit.expander())

	# 预览卡牌
	var preview_row := UIKit.hbox(18)
	preview_row.alignment = BoxContainer.ALIGNMENT_CENTER
	for cid in ["zeus_ares_shade", "nuwa_baize", "zeus_thunder_titan"]:
		preview_row.add_child(UIKit.card_widget(GameData.get_card(cid), Vector2(220, 320), false))
	root_v.add_child(preview_row)
	root_v.add_child(UIKit.gap(10))
	var preview_desc := UIKit.label("神话英雄 Q 版合家欢卡牌 · 纯单机离线可玩", 26, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	root_v.add_child(preview_desc)

	root_v.add_child(UIKit.expander())

	# 按钮区
	var btn_box := UIKit.vbox(20)
	root_v.add_child(btn_box)

	var has_save := SaveManager.has_run()
	if has_save:
		var cont_btn := UIKit.button("继续试炼", UIKit.GOLD, UIKit.DARK_TEXT, 42, 112)
		cont_btn.pressed.connect(_on_continue)
		btn_box.add_child(cont_btn)

	var new_btn := UIKit.button("新的试炼", UIKit.GREEN if has_save else UIKit.GOLD, UIKit.DARK_TEXT, 42, 112)
	new_btn.pressed.connect(func(): SceneRouter.goto("god_select"))
	btn_box.add_child(new_btn)

	var settings_btn := UIKit.button("设置", Color("#465184"), UIKit.TEXT, 36, 96)
	settings_btn.pressed.connect(func(): SceneRouter.goto("settings"))
	btn_box.add_child(settings_btn)

	root_v.add_child(UIKit.gap(16))
	var runs := int(SaveManager.get_meta_value("total_runs", 0))
	var wins := int(SaveManager.get_meta_value("total_wins", 0))
	var cleared: Array = SaveManager.get_meta_value("cleared_gods", [])
	var best := int(SaveManager.get_meta_value("best_layer", 0))
	var stats_text := "试炼 %d 次 · 通关 %d 次 · 已征服主神 %d/2 · 最远抵达第 %d 层" % [runs, wins, cleared.size(), best]
	root_v.add_child(UIKit.label(stats_text, 24, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	root_v.add_child(UIKit.label("v0.1.0 · Godot 4 单机版", 20, Color("#6f78a8"), HORIZONTAL_ALIGNMENT_CENTER))


func _on_continue() -> void:
	if RunManager.try_load_run():
		SceneRouter.goto(RunManager.resolve_entry_scene())
	else:
		SceneRouter.goto("god_select")
