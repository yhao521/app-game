extends Node
## 场景路由：统一管理各界面切换，避免各界面硬编码路径。

const SCENE_MAP := {
	"boot": "res://scenes/boot.tscn",
	"main_menu": "res://scenes/main_menu.tscn",
	"god_select": "res://scenes/god_select.tscn",
	"map": "res://scenes/map.tscn",
	"battle": "res://scenes/battle.tscn",
	"reward": "res://scenes/reward.tscn",
	"shop": "res://scenes/shop.tscn",
	"event": "res://scenes/event.tscn",
	"rest": "res://scenes/rest.tscn",
	"result": "res://scenes/result.tscn",
	"settings": "res://scenes/settings.tscn",
}

var _switching := false


func _notification(what: int) -> void:
	# Android 返回键（手势返回在部分设备上也会触发该通知）
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		handle_back_request()


func _unhandled_input(event: InputEvent) -> void:
	# 桌面端用 Esc 模拟返回键，便于调试与自动化验证
	if event.is_action_pressed("ui_cancel"):
		if handle_back_request():
			get_viewport().set_input_as_handled()


## 处理一次返回请求：优先交给当前界面（如战斗暂停/恢复），否则按路由表回退。
## 返回 true 表示已消费该返回事件（包括刻意忽略，防止误退出）。
func handle_back_request() -> bool:
	if _switching:
		return false
	var tree := get_tree()
	var scene := tree.current_scene
	if scene == null:
		return false
	var key := current_scene_key()
	if key == "":
		return false
	if scene.has_method("handle_back_request"):
		if bool(scene.call("handle_back_request")):
			return true
	var target := default_back_target(key)
	if target == "quit":
		tree.quit()
	elif target != "":
		goto(target)
	return true


## 返回键在各界面的默认落点："quit" 退出，"" 表示当前界面自行处理或忽略。
func default_back_target(key: String) -> String:
	match key:
		"main_menu":
			return "quit"
		"map", "god_select", "settings", "result":
			return "main_menu"
		_:
			# 战斗由界面决定弹暂停或恢复；奖励/商店/事件/休整不允许跳过
			return ""


func goto(key: String) -> void:
	if not SCENE_MAP.has(key):
		push_error("SceneRouter: 未知场景 %s" % key)
		return
	if _switching:
		return
	_switching = true
	var tree := get_tree()
	tree.paused = false
	# 延迟到帧末切换，避免在信号回调中释放当前场景导致崩溃
	call_deferred("_do_change", SCENE_MAP[key])


func _do_change(path: String) -> void:
	# 场景切换本身会延迟到帧末执行，这里立即解除锁，允许新场景的 _ready 中再次跳转
	var err := get_tree().change_scene_to_file(path)
	if err != OK:
		push_error("SceneRouter: 场景切换失败 %s" % path)
	_switching = false


func current_scene_key() -> String:
	var scene := get_tree().current_scene
	if scene == null:
		return ""
	for key in SCENE_MAP:
		if SCENE_MAP[key] == scene.scene_file_path:
			return key
	return ""
