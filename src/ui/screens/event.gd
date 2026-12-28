extends Control
## 奇遇事件界面：展示事件文本与选项，结算后显示结果。

var _root_v: VBoxContainer
var _error_label: Label


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("map")
	if not RunManager.has_run() or RunManager.run.pending_node.is_empty():
		SceneRouter.goto("map")
		return
	_render()


func _render() -> void:
	for c in get_children():
		if not (c is TextureRect):
			c.queue_free()
	var run: RunState = RunManager.run
	var node: Dictionary = run.pending_node
	var ev: Dictionary = GameData.chapter.events.get(str(node.get("event_id", "")), {})
	var color := Color("#4a6bd8")

	_root_v = UIKit.vbox(20)
	var margin := UIKit.wrap_safe(_root_v)
	add_child(margin)

	_root_v.add_child(UIKit.label("奇 遇", 40, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var event_panel := UIKit.panel(UIKit.PANEL.lerp(color, 0.15), 32, color, 28, 26)
	event_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_v.add_child(event_panel)
	var v := UIKit.vbox(22)
	event_panel.add_child(v)

	var result: Dictionary = node.get("event_result", {})
	var emblem_text := str(result.get("emblem", ev.get("emblem", "奇")))
	v.add_child(UIKit.emblem(emblem_text, color, 170, 84))
	v.add_child(UIKit.label(str(ev.get("name", "奇遇")), 48, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	if result.is_empty():
		v.add_child(UIKit.wrap_label(str(ev.get("text", "")), 32, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_LEFT))
		v.add_child(UIKit.gap(8))
		var options: Array = ev.get("options", [])
		for i in range(options.size()):
			var opt: Dictionary = options[i]
			var req := int(opt.get("requires_gold", 0))
			var label_text := str(opt.get("text", "继续"))
			if req > 0:
				label_text += "（需要 %d 金币）" % req
			var btn := UIKit.button(label_text, Color("#4b5db8") if req <= run.gold else Color("#3a4270"), UIKit.TEXT, 30, 104)
			btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			var idx := i
			btn.pressed.connect(func(): _on_option(idx))
			v.add_child(btn)
		_error_label = UIKit.label("", 26, UIKit.RED, HORIZONTAL_ALIGNMENT_CENTER)
		v.add_child(_error_label)
	else:
		# 再次进入时直接展示已结算结果，避免重复领取
		var chosen := str(result.get("chosen", ""))
		if chosen != "":
			v.add_child(UIKit.label("你的选择：%s" % chosen, 26, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
		v.add_child(UIKit.wrap_label(str(result.get("text", "")), 34, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
		v.add_child(UIKit.expander())
		var cont_btn := UIKit.button("继续前进", UIKit.GOLD, UIKit.DARK_TEXT, 38, 104)
		cont_btn.pressed.connect(_on_continue)
		v.add_child(cont_btn)


func _on_option(index: int) -> void:
	var res: Dictionary = RunManager.apply_event_option(index)
	if not bool(res.get("ok", false)):
		if _error_label != null:
			_error_label.text = str(res.get("message", "无法选择"))
		return
	_render()


func _on_continue() -> void:
	RunManager.finish_nonbattle_node()
	SceneRouter.goto("map")
