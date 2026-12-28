extends Control
## 休整节点：恢复生命或领取金币。


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("map")
	if not RunManager.has_run() or RunManager.run.pending_node.is_empty():
		SceneRouter.goto("map")
		return
	var run: RunState = RunManager.run
	var color := Color("#3fbf8f")

	var root_v := UIKit.vbox(22)
	var margin := UIKit.wrap_safe(root_v)
	add_child(margin)

	root_v.add_child(UIKit.label("休 整", 40, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))

	var panel := UIKit.panel(UIKit.PANEL.lerp(color, 0.15), 34, color, 30, 28)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_v.add_child(panel)
	var v := UIKit.vbox(22)
	panel.add_child(v)

	v.add_child(UIKit.emblem("营", color, 170, 84))
	v.add_child(UIKit.label("星河营地", 50, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.wrap_label("篝火噼啪作响，星河在头顶缓缓流淌。主神与英雄们难得可以喘口气。", 30, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.gap(10))

	# 当前状态
	var status := UIKit.hbox(16)
	status.alignment = BoxContainer.ALIGNMENT_CENTER
	status.add_child(UIKit.badge("生命 %d/%d" % [run.hp, run.max_hp], Color("#2a5a4a"), UIKit.GREEN, 28, 18, 8))
	status.add_child(UIKit.badge("金币 %d" % run.gold, Color("#5a4a1e"), UIKit.GOLD, 28, 18, 8))
	v.add_child(status)

	v.add_child(UIKit.expander())

	var rest_cfg: Dictionary = GameData.balance.rest
	var heal_amount: int = mini(run.max_hp - run.hp, int(ceil(run.max_hp * float(rest_cfg.heal_percent))))
	var gold_amount := int(rest_cfg.gold)

	var heal_btn := UIKit.button("休养生息：恢复 %d 点生命" % heal_amount, color, UIKit.DARK_TEXT, 34, 120)
	heal_btn.disabled = run.hp >= run.max_hp
	if heal_btn.disabled:
		heal_btn.text = "生命已满，无需休养"
	heal_btn.pressed.connect(func(): _choose("heal"))
	v.add_child(heal_btn)

	var gold_btn := UIKit.button("整装出发：获得 %d 金币" % gold_amount, UIKit.GOLD, UIKit.DARK_TEXT, 34, 120)
	gold_btn.pressed.connect(func(): _choose("gold"))
	v.add_child(gold_btn)


func _choose(kind: String) -> void:
	RunManager.rest_choose(kind)
	SceneRouter.goto("map")
