extends Control
## 设置界面：音量、震动与触感开关、教学引导、重置存档。

var _reset_armed := false
var _reset_btn: Button
var _hint_label: Label
var _screen_shake_btn: Button
var _vibration_btn: Button


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("menu")

	var root_v := UIKit.vbox(22)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	# 顶栏
	var top := UIKit.hbox(16)
	root_v.add_child(top)
	var back_btn := UIKit.button("返回", Color("#465184"), UIKit.TEXT, 30, 76)
	back_btn.custom_minimum_size = Vector2(150, 76)
	back_btn.pressed.connect(_go_back)
	top.add_child(back_btn)
	top.add_child(UIKit.expander())
	top.add_child(UIKit.label("设置", 44, UIKit.GOLD))
	top.add_child(UIKit.expander())
	var placeholder := Control.new()
	placeholder.custom_minimum_size = Vector2(150, 10)
	top.add_child(placeholder)

	# 音量面板
	var audio_panel := UIKit.panel(UIKit.PANEL, 30, UIKit.PANEL_BORDER, 28, 24)
	root_v.add_child(audio_panel)
	var audio_v := UIKit.vbox(20)
	audio_panel.add_child(audio_v)
	audio_v.add_child(UIKit.label("声音", 34, UIKit.GOLD))
	audio_v.add_child(_make_slider_row("背景音乐", "bgm"))
	audio_v.add_child(_make_slider_row("音效", "sfx"))

	# 体验与反馈
	var feel_panel := UIKit.panel(UIKit.PANEL, 30, UIKit.PANEL_BORDER, 28, 24)
	root_v.add_child(feel_panel)
	var feel_v := UIKit.vbox(16)
	feel_panel.add_child(feel_v)
	feel_v.add_child(UIKit.label("体验与反馈", 34, UIKit.GOLD))
	_screen_shake_btn = _make_toggle_button("屏幕震动", "screen_shake", true)
	feel_v.add_child(_screen_shake_btn)
	_vibration_btn = _make_toggle_button("触感反馈（移动端）", "vibration", true)
	feel_v.add_child(_vibration_btn)

	# 教学与存档
	var system_panel := UIKit.panel(UIKit.PANEL, 30, UIKit.PANEL_BORDER, 28, 24)
	root_v.add_child(system_panel)
	var system_v := UIKit.vbox(18)
	system_panel.add_child(system_v)
	system_v.add_child(UIKit.label("游戏与存档", 34, UIKit.GOLD))

	var tutorial_btn := UIKit.button("重置新手引导（下次战斗重新提示）", Color("#465184"), UIKit.TEXT, 28, 88)
	tutorial_btn.pressed.connect(_on_reset_tutorial)
	system_v.add_child(tutorial_btn)

	_reset_btn = UIKit.button("清除全部存档", Color("#8e2f3f"), UIKit.TEXT, 30, 88)
	_reset_btn.pressed.connect(_on_reset_clicked)
	system_v.add_child(_reset_btn)

	_hint_label = UIKit.label("", 26, UIKit.GREEN, HORIZONTAL_ALIGNMENT_CENTER)
	system_v.add_child(_hint_label)

	root_v.add_child(UIKit.expander())

	var info := UIKit.vbox(6)
	root_v.add_child(info)
	info.add_child(UIKit.label("众神擂台：英雄牌局  v0.1.0", 26, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	info.add_child(UIKit.label("单机离线 · Godot 4 · 首版 MVP", 22, Color("#6f78a8"), HORIZONTAL_ALIGNMENT_CENTER))


func _make_slider_row(title: String, key: String) -> Control:
	var v := UIKit.vbox(6)
	var row := UIKit.hbox(12)
	v.add_child(row)
	row.add_child(UIKit.label(title, 30, UIKit.TEXT))
	row.add_child(UIKit.expander())
	var value_label := UIKit.label("", 28, UIKit.GOLD)
	row.add_child(value_label)
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 5
	slider.value = float(SaveManager.get_setting(key, 0.8)) * 100.0
	slider.custom_minimum_size = Vector2(0, 56)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(slider)
	value_label.text = "%d%%" % int(slider.value)
	slider.value_changed.connect(func(val: float):
		value_label.text = "%d%%" % int(val)
		SaveManager.set_setting(key, val / 100.0)
		AudioManager.apply_volumes()
	)
	return v


func _make_toggle_button(title: String, key: String, default_on: bool) -> Button:
	var btn := UIKit.button("", Color("#465184"), UIKit.TEXT, 30, 88)
	var initial_on := bool(SaveManager.get_setting(key, default_on))
	btn.text = "%s：%s" % [title, "开" if initial_on else "关"]
	btn.pressed.connect(func():
		var next_on := not bool(SaveManager.get_setting(key, default_on))
		SaveManager.set_setting(key, next_on)
		btn.text = "%s：%s" % [title, "开" if next_on else "关"]
	)
	return btn


func _on_reset_tutorial() -> void:
	SaveManager.set_meta_value("tutorial_done", false)
	_show_hint("已重置新手引导，下次进入战斗时将重新提示。", UIKit.GREEN)


func _on_reset_clicked() -> void:
	if not _reset_armed:
		_reset_armed = true
		_reset_btn.text = "再次点击确认清除全部存档！"
		_reset_btn.add_theme_color_override("font_color", UIKit.GOLD)
		return
	SaveManager.reset_all()
	AudioManager.apply_volumes()
	RunManager.run = null
	RunManager.last_result = {}
	_reset_armed = false
	_reset_btn.text = "清除全部存档"
	_reset_btn.add_theme_color_override("font_color", UIKit.TEXT)
	_run_updated_highlight()
	_show_hint("存档已清除，音量设置已恢复默认。", UIKit.GREEN)


func _run_updated_highlight() -> void:
	pass


func _show_hint(text: String, color: Color) -> void:
	_hint_label.text = text
	_hint_label.add_theme_color_override("font_color", color)


func _go_back() -> void:
	RunManager.try_load_run()
	if RunManager.has_run():
		SceneRouter.goto(RunManager.resolve_entry_scene())
	else:
		SceneRouter.goto("main_menu")


func handle_back_request() -> bool:
	_go_back()
	return true
