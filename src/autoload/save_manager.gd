extends Node
## 存读档单例：管理设置、全局记录与当前试炼进度（user://save.json）。

const SAVE_PATH := "user://save.json"
const BAK_PATH := "user://save.bak.json"
const TMP_PATH := "user://save.tmp.json"
const SAVE_VERSION := 1

var data: Dictionary = {}
var _path_override := ""   # 仅测试使用：替换存档路径，避免污染真实存档


func _ready() -> void:
	load_save()


func _save_path() -> String:
	return _path_override if _path_override != "" else SAVE_PATH


func _bak_path() -> String:
	return (_path_override + ".bak") if _path_override != "" else BAK_PATH


func _tmp_path() -> String:
	return (_path_override + ".tmp") if _path_override != "" else TMP_PATH


func _default_settings() -> Dictionary:
	return {"bgm": 0.8, "sfx": 0.8, "screen_shake": true, "vibration": true}


func _default_meta() -> Dictionary:
	return {
		"tutorial_done": false,
		"cleared_gods": [],
		"total_runs": 0,
		"total_wins": 0,
		"best_layer": 0,
	}


func _default_data() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"settings": _default_settings(),
		"meta": _default_meta(),
		"run": null,
	}


func load_save() -> void:
	data = _default_data()
	var loaded := _try_load(_save_path())
	if loaded.is_empty():
		# 主存档损坏时尝试备份
		loaded = _try_load(_bak_path())
	if loaded.is_empty():
		return
	_merge_loaded(loaded)


func _try_load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	if text.strip_edges().is_empty():
		return {}
	var parsed = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return {}
	return parsed


func _merge_loaded(loaded: Dictionary) -> void:
	var version := int(loaded.get("version", 0))
	if version > SAVE_VERSION:
		push_warning("存档版本高于当前程序，已按默认配置读取")
		return
	# 逐步迁移的入口：未来版本在此按 version 升级
	var settings: Dictionary = loaded.get("settings", {})
	for key in _default_settings():
		if settings.has(key):
			data.settings[key] = settings[key]
	var meta: Dictionary = loaded.get("meta", {})
	for key in _default_meta():
		if meta.has(key):
			data.meta[key] = meta[key]
	data.meta.tutorial_done = bool(data.meta.tutorial_done)
	data.meta.total_runs = int(data.meta.total_runs)
	data.meta.total_wins = int(data.meta.total_wins)
	data.meta.best_layer = int(data.meta.best_layer)
	var cleared: Array = []
	for g in data.meta.cleared_gods:
		cleared.append(str(g))
	data.meta.cleared_gods = cleared
	var run = loaded.get("run", null)
	if run is Dictionary and not run.is_empty():
		data.run = run
		data.meta.tutorial_done = bool(data.meta.tutorial_done)
	data.settings.bgm = clampf(float(data.settings.bgm), 0.0, 1.0)
	data.settings.sfx = clampf(float(data.settings.sfx), 0.0, 1.0)
	data.settings.screen_shake = bool(data.settings.screen_shake)
	data.settings.vibration = bool(data.settings.vibration)


func write_save() -> bool:
	var text := JSON.stringify(data, "\t")
	# 1. 写临时文件
	var f := FileAccess.open(_tmp_path(), FileAccess.WRITE)
	if f == null:
		push_error("无法写入存档临时文件")
		return false
	f.store_string(text)
	f.close()
	# 2. 旧存档备份为 .bak
	if FileAccess.file_exists(_save_path()):
		var old_text := FileAccess.get_file_as_string(_save_path())
		if not old_text.is_empty():
			var bak := FileAccess.open(_bak_path(), FileAccess.WRITE)
			if bak != null:
				bak.store_string(old_text)
				bak.close()
	# 3. 原子替换
	var err := DirAccess.rename_absolute(ProjectSettings.globalize_path(_tmp_path()), ProjectSettings.globalize_path(_save_path()))
	if err != OK:
		# 某些平台不支持覆盖式重命名，退化为直接写入
		var direct := FileAccess.open(_save_path(), FileAccess.WRITE)
		if direct == null:
			push_error("无法写入存档文件")
			return false
		direct.store_string(text)
		direct.close()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_tmp_path()))
	return true


# ---- 设置 ----

func get_setting(key: String, fallback = null):
	return data.settings.get(key, fallback)


func set_setting(key: String, value) -> void:
	data.settings[key] = value
	write_save()


# ---- 全局记录 ----

func get_meta_value(key: String, fallback = null):
	return data.meta.get(key, fallback)


func set_meta_value(key: String, value) -> void:
	data.meta[key] = value
	write_save()


func is_tutorial_done() -> bool:
	return bool(data.meta.get("tutorial_done", false))


func mark_tutorial_done() -> void:
	data.meta["tutorial_done"] = true
	write_save()


func record_run(victory: bool, god_id: String, layer_reached: int) -> void:
	data.meta.total_runs = int(data.meta.get("total_runs", 0)) + 1
	if victory:
		data.meta.total_wins = int(data.meta.get("total_wins", 0)) + 1
		var cleared: Array = data.meta.get("cleared_gods", [])
		if not cleared.has(god_id):
			cleared.append(god_id)
		data.meta["cleared_gods"] = cleared
	data.meta.best_layer = max(int(data.meta.get("best_layer", 0)), layer_reached)
	data.run = null
	write_save()


# ---- 当前试炼 ----

func save_run(run_dict: Dictionary) -> void:
	data.run = run_dict
	write_save()


func load_run() -> Dictionary:
	var r = data.get("run", null)
	if r is Dictionary and not r.is_empty():
		return r.duplicate(true)
	return {}


func has_run() -> bool:
	var r = data.get("run", null)
	return r is Dictionary and not r.is_empty()


func clear_run() -> void:
	data.run = null
	write_save()


func reset_all() -> void:
	data = _default_data()
	write_save()
