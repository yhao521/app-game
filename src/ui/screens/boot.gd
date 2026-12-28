extends Control
## 启动场景：加载数据、恢复存档并跳转到对应界面。


func _ready() -> void:
	UIKit.setup_screen(self)

	var v := UIKit.vbox(18)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	var margin := UIKit.wrap_safe(v)
	add_child(margin)

	v.add_child(UIKit.emblem("擂", Color("#4a3aa8"), 150, 76, UIKit.GOLD))
	v.add_child(UIKit.label("众神擂台：英雄牌局", 54, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.label("正在准备擂台……", 30, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))

	if not GameData.loaded:
		var err_text := "数据校验失败：\n" + "\n".join(PackedStringArray(GameData.validation_errors.slice(0, 6)))
		v.add_child(UIKit.wrap_label(err_text, 24, UIKit.RED, 900.0, HORIZONTAL_ALIGNMENT_CENTER))
		push_error(err_text)
		return

	await get_tree().process_frame
	await get_tree().process_frame
	RunManager.try_load_run()
	SceneRouter.goto(RunManager.resolve_entry_scene())
