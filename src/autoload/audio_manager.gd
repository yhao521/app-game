extends Node
## 音频管理：BGM 与音效播放。资源缺失时静默跳过，方便先跑通玩法再补音频素材。

const BGM_DIR := "res://assets/audio/bgm/"
const SFX_DIR := "res://assets/audio/sfx/"
const SFX_POOL_SIZE := 6

var _bgm_player: AudioStreamPlayer
var _sfx_players: Array = []
var _sfx_index := 0
var _bgm_name := ""
var _bgm_suspended := false   # 切后台/失焦挂起标记，回到前台恢复
var _sfx_last_ms := {}   # 同名音效去重时间戳，避免同一拍内多次命中叠成噪音


func _ready() -> void:
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.bus = "Master"
	add_child(_bgm_player)
	for _i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_sfx_players.append(p)
	apply_volumes()


func _notification(what: int) -> void:
	# 切后台或失去焦点时暂停 BGM，回到前台后恢复
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_set_bgm_paused(true)
	elif what == NOTIFICATION_APPLICATION_RESUMED or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_set_bgm_paused(false)


func _set_bgm_paused(paused: bool) -> void:
	_bgm_suspended = paused
	if _bgm_player != null:
		# stream 为空时引擎会忽略并重置 stream_paused，因此仅在已装载时写入
		_bgm_player.stream_paused = paused and _bgm_player.stream != null


func is_bgm_paused() -> bool:
	return _bgm_suspended


func _setting(key: String, fallback: float) -> float:
	if has_node("/root/SaveManager"):
		return float(SaveManager.get_setting(key, fallback))
	return fallback


func apply_volumes() -> void:
	# 首版只有 Master 总线：分别控制 BGM 播放器与音效池的音量，后续可扩展独立总线
	if _bgm_player != null:
		_bgm_player.volume_db = linear_to_db(maxf(0.0001, _setting("bgm", 0.8)))
	for p in _sfx_players:
		p.volume_db = linear_to_db(maxf(0.0001, _setting("sfx", 0.8)))


func play_bgm(track_name: String) -> void:
	if track_name == _bgm_name and _bgm_player.playing:
		return
	_bgm_name = track_name
	for ext in [".ogg", ".mp3", ".wav"]:
		var path: String = BGM_DIR + track_name + ext
		if ResourceLoader.exists(path):
			var stream = load(path)
			if stream != null:
				_enable_loop(stream)
				_bgm_player.stream = stream
				_bgm_player.play()
				_bgm_player.stream_paused = _bgm_suspended
				return
	_bgm_player.stop()


func _enable_loop(stream) -> void:
	# 统一给 BGM 打开循环（WAV 导入默认不循环）
	if stream is AudioStreamWAV:
		var wav := stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = int(round(wav.get_length() * float(wav.mix_rate)))
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = true
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true


func stop_bgm() -> void:
	_bgm_name = ""
	_bgm_player.stop()


func play_sfx(sfx_name: String) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_sfx_last_ms.get(sfx_name, -1000)) < 35:
		return
	_sfx_last_ms[sfx_name] = now
	for ext in [".ogg", ".wav", ".mp3"]:
		var path: String = SFX_DIR + sfx_name + ext
		if ResourceLoader.exists(path):
			var stream = load(path)
			if stream != null:
				var p: AudioStreamPlayer = _sfx_players[_sfx_index]
				_sfx_index = (_sfx_index + 1) % _sfx_players.size()
				p.stream = stream
				p.play()
				return
