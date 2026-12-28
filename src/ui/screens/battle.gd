extends Control
## 战斗界面：三路战场 + 手牌拖拽出牌 + 自动战斗表现 + 主神觉醒 + 教学/暂停。

const LANE_NAMES := ["上", "中", "下"]
const HAND_CARD_SIZE := Vector2(120, 222)
const SLOT_SIZE := Vector2(90, 180)

var sim: BattleSim
var config: Dictionary = {}
var god: Dictionary = {}
var god_color := Color.WHITE

# 计时
var _accum := 0.0
var _speed := 1.0
var _paused := false
var _tutorial_open := false
var _ended := false
var _end_timer := 0.0
var _end_dispatched := false

# 节点引用
var _enemy_panel: PanelContainer
var _enemy_emblem: PanelContainer
var _enemy_name_label: Label
var _boss_phase_badge: PanelContainer
var _boss_phase_label: Label
var _enemy_hp_bar: ProgressBar
var _enemy_hp_label: Label
var _lane_panels: Array = []
var _slot_panels: Array = []          # [lane][side] -> Array[PanelContainer]
var _god_panel: PanelContainer
var _god_hp_bar: ProgressBar
var _god_hp_label: Label
var _awaken_bar: ProgressBar
var _awaken_label: Label
var _awaken_btn: Button
var _energy_label: Label
var _energy_bar: ProgressBar
var _hand_bar: HBoxContainer
var _speed_btn: Button

# 动态刷新缓存
var _field_sig_cache := ""
var _hand_sig_cache := ""
var _awaken_ui_ready = null
var _god_hp_bucket := -1

# 拖拽状态
var _dragging := false
var _drag_index := -1
var _drag_ghost: Control = null
var _highlight_lane := -1

# 表现层
var _content_margin: MarginContainer = null
var _pause_layer: CanvasLayer = null
var _shake_tween: Tween = null
var _fx_layer: Control
var _banner_label: Label
var _banner_tween: Tween = null
var _tutorial_layer: CanvasLayer = null
var _tut_page := 0
var _tut_title: Label
var _tut_text: Label
var _tut_emblem: PanelContainer
var _tut_emblem_box: VBoxContainer
var _tut_next_btn: Button


func _ready() -> void:
	UIKit.setup_screen(self)
	AudioManager.play_bgm("battle")
	if not RunManager.has_run() or RunManager.run.pending_node.is_empty():
		SceneRouter.goto("main_menu")
		return
	config = RunManager.build_battle_config()
	if config.is_empty():
		SceneRouter.goto("map")
		return
	sim = BattleSim.new()
	sim.setup(GameData.get_battle_data(), config)
	god = sim.god
	god_color = UIKit.god_color(str(god.id))

	_build_ui()
	_refresh_all()
	if not SaveManager.is_tutorial_done():
		_show_tutorial()


func _notification(what: int) -> void:
	# 切后台或窗口失焦时自动暂停，防止回到游戏时战斗已经结束
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and DisplayServer.get_name() == "headless":
		return
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if sim != null and not _ended and not _tutorial_open and not _paused:
			_on_pause_pressed(true)


# ============================================================
# 界面构建
# ============================================================

func _build_ui() -> void:
	var root_v := UIKit.vbox(10)
	_content_margin = UIKit.wrap_safe(root_v)
	add_child(_content_margin)

	# ---- 顶栏 ----
	var top := UIKit.hbox(10)
	root_v.add_child(top)
	var pause_btn := UIKit.button("暂停", Color("#3a4270"), UIKit.TEXT, 26, 64)
	pause_btn.custom_minimum_size = Vector2(130, 64)
	pause_btn.pressed.connect(_on_pause_pressed)
	top.add_child(pause_btn)
	top.add_child(UIKit.expander())
	top.add_child(UIKit.label(str(sim.encounter.get("name", "战斗")), 36, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	top.add_child(UIKit.expander())
	_speed_btn = UIKit.button("速度 ×1", Color("#3a4270"), UIKit.TEXT, 26, 64)
	_speed_btn.custom_minimum_size = Vector2(170, 64)
	_speed_btn.pressed.connect(_on_speed_pressed)
	top.add_child(_speed_btn)

	# ---- 敌方核心 / Boss 面板 ----
	var enemy_col := Color("#8e3b6b")
	_enemy_panel = UIKit.panel(Color("#2a1f45"), 26, Color("#7a4a8e"), 18, 12)
	root_v.add_child(_enemy_panel)
	var eh := UIKit.hbox(14)
	_enemy_panel.add_child(eh)
	var enemy_emblem_text := "混" if sim.boss_active else "妖"
	_enemy_emblem = UIKit.emblem(enemy_emblem_text, enemy_col, 64, 32)
	eh.add_child(_enemy_emblem)
	var ev := UIKit.vbox(6)
	ev.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	eh.add_child(ev)
	var etop := UIKit.hbox(8)
	ev.add_child(etop)
	var enemy_name := str(sim.boss_cfg.get("name", sim.encounter.get("core_name", "敌方核心"))) if sim.boss_active else str(sim.encounter.get("core_name", "敌方核心"))
	_enemy_name_label = UIKit.label(enemy_name, 30, UIKit.TEXT)
	etop.add_child(_enemy_name_label)
	etop.add_child(UIKit.expander())
	_boss_phase_badge = UIKit.badge("阶段 1/3", Color("#5a2440"), UIKit.GOLD, 22, 12, 4)
	_boss_phase_label = _boss_phase_badge.get_child(0) as Label
	_boss_phase_badge.visible = sim.boss_active
	etop.add_child(_boss_phase_badge)
	_enemy_hp_bar = UIKit.bar(UIKit.RED, 22)
	_enemy_hp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ev.add_child(_enemy_hp_bar)
	_enemy_hp_label = UIKit.label("", 26, UIKit.GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	_enemy_hp_label.custom_minimum_size.x = 130
	_enemy_hp_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	eh.add_child(_enemy_hp_label)

	root_v.add_child(UIKit.expander())

	# ---- 三路战场 ----
	var field_v := UIKit.vbox(10)
	root_v.add_child(field_v)
	for lane in range(3):
		_build_lane(field_v, lane)

	root_v.add_child(UIKit.expander())

	# ---- 主神面板 ----
	_god_panel = UIKit.panel(Color("#1d2748"), 26, god_color, 16, 12)
	root_v.add_child(_god_panel)
	var gh := UIKit.hbox(14)
	_god_panel.add_child(gh)
	gh.add_child(UIKit.emblem(str(god.emblem), god_color, 64, 32))
	var gv := UIKit.vbox(6)
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gh.add_child(gv)
	var gtop := UIKit.hbox(8)
	gv.add_child(gtop)
	gtop.add_child(UIKit.label("%s · 主神" % str(god.name), 26, UIKit.TEXT))
	gtop.add_child(UIKit.expander())
	_god_hp_label = UIKit.label("", 26, UIKit.GREEN)
	gtop.add_child(_god_hp_label)
	_god_hp_bar = UIKit.bar(UIKit.GREEN, 22)
	gv.add_child(_god_hp_bar)

	var av := UIKit.vbox(4)
	av.custom_minimum_size.x = 372
	gh.add_child(av)
	var atop := UIKit.hbox(6)
	av.add_child(atop)
	atop.add_child(UIKit.label("觉醒", 22, UIKit.TEXT_DIM))
	atop.add_child(UIKit.expander())
	_awaken_label = UIKit.label("0/100", 22, UIKit.GOLD)
	atop.add_child(_awaken_label)
	_awaken_bar = UIKit.bar(UIKit.PURPLE, 12)
	av.add_child(_awaken_bar)
	_awaken_btn = UIKit.button("觉醒充能中…", Color("#8a6a1e"), UIKit.DARK_TEXT, 24, 62)
	_awaken_btn.disabled = true
	_awaken_btn.pressed.connect(_on_awaken_pressed)
	av.add_child(_awaken_btn)

	# ---- 能量与手牌 ----
	var energy_row := UIKit.hbox(12)
	root_v.add_child(energy_row)
	_energy_label = UIKit.label("能量 0/10", 30, UIKit.GOLD)
	energy_row.add_child(_energy_label)
	_energy_bar = UIKit.bar(UIKit.GOLD, 18)
	_energy_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_energy_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	energy_row.add_child(_energy_bar)
	energy_row.add_child(UIKit.label("拖拽卡牌到战线出牌", 22, UIKit.TEXT_DIM))

	_hand_bar = UIKit.hbox(5)
	_hand_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_bar.custom_minimum_size = Vector2(0, 228)
	root_v.add_child(_hand_bar)

	# ---- 表现层（飘字 / 横幅 / 拖拽幽灵）----
	_fx_layer = Control.new()
	_fx_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fx_layer)

	_banner_label = UIKit.label("", 58, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_banner_label.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.12, 0.92))
	_banner_label.add_theme_constant_override("outline_size", 12)
	_banner_label.position = Vector2(20, 700)
	_banner_label.custom_minimum_size = Vector2(1040, 0)
	_banner_label.modulate.a = 0.0
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(_banner_label)


func _make_slot_panel() -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = SLOT_SIZE
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", UIKit.flat_sb(Color(1, 1, 1, 0.04), 16, 2, Color(1, 1, 1, 0.07)))
	return p


func _build_lane(parent: VBoxContainer, lane: int) -> void:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(0, 206)
	panel.add_theme_stylebox_override("panel", UIKit.panel_sb(Color("#171c40"), 24, 2, Color("#343d72"), 10, 10))
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(panel)
	_lane_panels.append(panel)

	var row := UIKit.hbox(5)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	var p_slots: Array = []
	for _i in range(5):
		var s := _make_slot_panel()
		p_slots.append(s)
		row.add_child(s)

	var tag := UIKit.vbox(0)
	tag.custom_minimum_size = Vector2(30, 0)
	tag.alignment = BoxContainer.ALIGNMENT_CENTER
	tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tag.add_child(UIKit.label(LANE_NAMES[lane], 24, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	tag.add_child(UIKit.label("◆", 14, Color("#5662a8"), HORIZONTAL_ALIGNMENT_CENTER))
	row.add_child(tag)

	var e_slots: Array = []
	for _i in range(5):
		var s2 := _make_slot_panel()
		e_slots.append(s2)
		row.add_child(s2)

	_slot_panels.append([p_slots, e_slots])


# ============================================================
# 刷新
# ============================================================

func _refresh_all() -> void:
	_refresh_status()
	var fsig := _field_signature()
	if fsig != _field_sig_cache:
		_field_sig_cache = fsig
		_refresh_field()
	if not _dragging:
		var hsig := _hand_signature()
		if hsig != _hand_sig_cache:
			_hand_sig_cache = hsig
			_refresh_hand()


func _refresh_status() -> void:
	if sim == null:
		return
	# 敌方核心
	_enemy_hp_bar.max_value = max(1, sim.enemy_max_hp)
	_enemy_hp_bar.value = sim.enemy_hp
	_enemy_hp_label.text = "%d/%d" % [sim.enemy_hp, sim.enemy_max_hp]
	if sim.boss_active:
		var phases: int = max(1, sim.boss_phases.size())
		_boss_phase_badge.visible = true
		_boss_phase_label.text = "阶段 %d/%d" % [sim.boss_phase + 1, phases]
	elif sim.core_guarded():
		_boss_phase_badge.visible = true
		_boss_phase_label.text = "结界 · 余 %d 波" % sim.guard_waves_left()
	else:
		_boss_phase_badge.visible = false

	# 主神生命
	_god_hp_bar.max_value = max(1, sim.player_max_hp)
	_god_hp_bar.value = sim.player_hp
	_god_hp_label.text = "%d/%d" % [sim.player_hp, sim.player_max_hp]
	var pct := float(sim.player_hp) / float(max(1, sim.player_max_hp))
	var bucket := 0 if pct > 0.5 else (1 if pct > 0.25 else 2)
	if bucket != _god_hp_bucket:
		_god_hp_bucket = bucket
		var col := UIKit.GREEN if bucket == 0 else (UIKit.ORANGE if bucket == 1 else UIKit.RED)
		_god_hp_bar.add_theme_stylebox_override("fill", UIKit.flat_sb(col, 11))
		_god_hp_label.add_theme_color_override("font_color", col)

	# 觉醒
	_awaken_bar.max_value = sim.awakening_max
	_awaken_bar.value = sim.awakening_charge
	_awaken_label.text = "%d/100" % int(floor(sim.awakening_charge))
	var ready: bool = sim.awakening_ready and not sim.finished
	if _awaken_ui_ready != ready:
		_awaken_ui_ready = ready
		_awaken_btn.disabled = not ready
		if ready:
			_awaken_btn.text = "释放 · %s！" % str(god.awakening.name)
		else:
			_awaken_btn.text = "觉醒充能中…"

	# 能量
	_energy_label.text = "能量 %d/%d" % [sim.energy, sim.max_energy]
	_energy_bar.max_value = sim.max_energy
	_energy_bar.value = sim.energy


func _field_signature() -> String:
	var parts: Array = []
	for lane in range(3):
		for side in range(2):
			for u in sim.get_lane_units(lane, side):
				parts.append("%d_%d_%d_%d_%d_%d_%s" % [u.uid, u.hp, u.max_hp, u.shield, u.atk, u.splash_buff, str(u.name)])
	return "|".join(parts)


func _refresh_field() -> void:
	for lane in range(3):
		for side in range(2):
			var units: Array = sim.get_lane_units(lane, side)
			for i in range(5):
				var unit: UnitState = units[i] if i < units.size() else null
				_fill_slot(_slot_panels[lane][side][i], unit, lane, side)


func _fill_slot(panel: PanelContainer, unit: UnitState, lane: int, side: int) -> void:
	for ch in panel.get_children():
		panel.remove_child(ch)
		ch.queue_free()
	if unit == null:
		panel.add_theme_stylebox_override("panel", UIKit.flat_sb(Color(1, 1, 1, 0.04), 16, 2, Color(1, 1, 1, 0.07)))
		return
	var tint := god_color if side == 0 else Color("#b04a6e")
	var bg := god_color.darkened(0.62) if side == 0 else Color("#45203a")
	var sb := UIKit.panel_sb(bg, 16, 3, tint.lightened(0.18), 4, 6)
	panel.add_theme_stylebox_override("panel", sb)
	var v := UIKit.vbox(2)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	panel.add_child(v)
	_ignore_mouse_recursive(v)

	var top := UIKit.hbox(2)
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(top)
	top.add_child(UIKit.label("攻%d" % unit.atk, 19, UIKit.ORANGE))
	if unit.splash_buff > 0:
		top.add_child(UIKit.label("溅", 18, UIKit.GOLD))

	v.add_child(UIKit.emblem(unit.emblem, tint, 44, 23))
	var nm := UIKit.label(unit.short_name, 16, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	nm.clip_text = true
	nm.custom_minimum_size.x = 78
	nm.autowrap_mode = TextServer.AUTOWRAP_OFF
	v.add_child(nm)

	var hp_col := UIKit.GREEN if side == 0 else Color("#ff8a7a")
	var hp_bar := UIKit.bar(hp_col, 9)
	hp_bar.max_value = max(1, unit.max_hp)
	hp_bar.value = max(0, unit.hp)
	v.add_child(hp_bar)
	v.add_child(UIKit.label("%d/%d" % [max(0, unit.hp), unit.max_hp], 15, UIKit.TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	if unit.shield > 0:
		v.add_child(UIKit.label("盾%d" % unit.shield, 16, UIKit.BLUE, HORIZONTAL_ALIGNMENT_CENTER))
	else:
		v.add_child(UIKit.label(" ", 16, UIKit.BLUE, HORIZONTAL_ALIGNMENT_CENTER))


func _hand_signature() -> String:
	var parts: Array = []
	for cid in sim.hand:
		var card: Dictionary = GameData.get_card(str(cid))
		var affordable := 1 if sim.energy >= int(card.get("cost", 0)) else 0
		parts.append("%s:%d" % [str(cid), affordable])
	return "|".join(parts)


func _refresh_hand() -> void:
	for ch in _hand_bar.get_children():
		_hand_bar.remove_child(ch)
		ch.queue_free()
	for i in range(sim.hand.size()):
		var cid := str(sim.hand[i])
		var card: Dictionary = GameData.get_card(cid)
		var cw := UIKit.card_widget(card, HAND_CARD_SIZE, false)
		cw.mouse_filter = Control.MOUSE_FILTER_STOP
		cw.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		_ignore_mouse_children(cw)
		if sim.energy < int(card.get("cost", 0)):
			cw.modulate = Color(0.62, 0.62, 0.72, 0.9)
		var idx := i
		cw.gui_input.connect(func(ev: InputEvent): _on_card_gui_input(ev, idx))
		_hand_bar.add_child(cw)


func _ignore_mouse_children(node: Node) -> void:
	for ch in node.get_children():
		if ch is Control:
			(ch as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_mouse_children(ch)


func _ignore_mouse_recursive(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		_ignore_mouse_recursive(ch)


# ============================================================
# 拖拽出牌
# ============================================================

func _on_card_gui_input(event: InputEvent, index: int) -> void:
	if _paused or _tutorial_open or _ended or sim == null or sim.finished:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start_drag(index)
		elif _dragging:
			_finish_drag()
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_update_drag()
		accept_event()


func _start_drag(index: int) -> void:
	if index < 0 or index >= sim.hand.size():
		return
	_cancel_drag()
	_dragging = true
	_drag_index = index
	var card: Dictionary = GameData.get_card(str(sim.hand[index]))
	_drag_ghost = UIKit.card_widget(card, Vector2(150, 270), false)
	_drag_ghost.modulate = Color(1, 1, 1, 0.94)
	_ignore_mouse_recursive(_drag_ghost)
	_fx_layer.add_child(_drag_ghost)
	_update_drag()


func _update_drag() -> void:
	if not _dragging or _drag_ghost == null:
		return
	var mouse := get_global_mouse_position()
	_drag_ghost.position = mouse - Vector2(75, 215)
	var lane := -1
	for i in range(3):
		if _lane_panels[i].get_global_rect().has_point(mouse):
			lane = i
			break
	if lane != _highlight_lane:
		_highlight_lane = lane
		_update_lane_highlight()
	if lane >= 0 and not sim.can_play_card(_drag_index, lane):
		_drag_ghost.modulate = Color(1.0, 0.72, 0.72, 0.94)
	else:
		_drag_ghost.modulate = Color(1, 1, 1, 0.94)


func _finish_drag() -> void:
	var lane := _highlight_lane
	var index := _drag_index
	_clear_drag_visuals()
	if lane >= 0:
		_try_play(index, lane)


func _cancel_drag() -> void:
	_clear_drag_visuals()


func _clear_drag_visuals() -> void:
	_dragging = false
	_drag_index = -1
	if _drag_ghost != null:
		_drag_ghost.queue_free()
		_drag_ghost = null
	if _highlight_lane != -1:
		_highlight_lane = -1
		_update_lane_highlight()


func _update_lane_highlight() -> void:
	for i in range(3):
		if i == _highlight_lane:
			var valid: bool = _drag_index >= 0 and (_drag_index < sim.hand.size()) and sim.can_play_card(_drag_index, i)
			if valid:
				_lane_panels[i].add_theme_stylebox_override("panel", UIKit.panel_sb(Color("#2a3570"), 24, 4, UIKit.GOLD, 10, 10))
			else:
				_lane_panels[i].add_theme_stylebox_override("panel", UIKit.panel_sb(Color("#3a2038"), 24, 4, UIKit.RED, 10, 10))
		else:
			_lane_panels[i].add_theme_stylebox_override("panel", UIKit.panel_sb(Color("#171c40"), 24, 2, Color("#343d72"), 10, 10))


func _try_play(index: int, lane: int) -> void:
	if sim == null or sim.finished:
		return
	if sim.play_card(index, lane):
		AudioManager.play_sfx("play")
		_process_events(sim.drain_events())
		_refresh_all()
	else:
		if index >= 0 and index < sim.hand.size():
			var card: Dictionary = GameData.get_card(str(sim.hand[index]))
			if sim.energy < int(card.get("cost", 0)):
				_show_banner("能量不足！", UIKit.RED, 0.7, 42)
			elif card.get("type", "") == "unit" and sim.get_lane_units(lane, 0).size() >= int(GameData.balance.lane_capacity):
				_show_banner("该战线已满！", UIKit.RED, 0.7, 42)
			else:
				_show_banner("现在无法出牌", UIKit.RED, 0.7, 42)


func _on_awaken_pressed() -> void:
	if _paused or _ended or sim == null or sim.finished:
		return
	if sim.activate_awakening():
		AudioManager.play_sfx("awaken")
		_process_events(sim.drain_events())
		_refresh_all()


# ============================================================
# 主循环
# ============================================================

func _process(delta: float) -> void:
	if sim == null:
		return
	if _ended:
		_end_timer -= delta
		if _end_timer <= 0.0 and not _end_dispatched:
			_end_dispatched = true
			_dispatch_end()
		return
	if _paused or _tutorial_open:
		return
	var tick_sec := float(GameData.balance.tick_seconds)
	_accum += delta * _speed
	var guard := 0
	while _accum >= tick_sec and not sim.finished and guard < 8:
		guard += 1
		_accum -= tick_sec
		sim.tick()
		_process_events(sim.drain_events())
	_refresh_all()
	if sim.finished and not _ended:
		_ended = true
		_end_timer = 1.5
		_end_dispatched = false
		_cancel_drag()
		_refresh_all()


func _dispatch_end() -> void:
	RunManager.resolve_battle(sim.victory, {
		"god_hp": sim.player_hp,
		"ticks": sim.tick_index,
		"damage_dealt": int(sim.stats.get("damage_dealt", 0)),
	})
	if sim.victory:
		SceneRouter.goto("reward")
	else:
		SceneRouter.goto("result")


func _on_speed_pressed() -> void:
	_speed = 2.0 if _speed < 1.5 else 1.0
	_speed_btn.text = "速度 ×%d" % int(_speed)


# ============================================================
# 事件 -> 表现
# ============================================================

func _process_events(events: Array) -> void:
	for e in events:
		match str(e.get("type", "")):
			"damage_dealt":
				var amount := int(e.get("amount", 0))
				var absorbed := int(e.get("absorbed", 0))
				var side := int(e.get("side", 0))
				var pos := _slot_center(int(e.get("lane", 1)), side, int(e.get("slot", -1)))
				if amount > 0:
					_spawn_float("-%d" % amount, pos, UIKit.GOLD if side == 1 else UIKit.RED, 38)
				if absorbed > 0:
					_spawn_float("盾-%d" % absorbed, pos + Vector2(0, 26), Color("#8fd0ff"), 26)
				AudioManager.play_sfx("hit")
			"unit_healed":
				var pos2 := _slot_center(int(e.get("lane", 1)), int(e.get("side", 0)), int(e.get("slot", -1)))
				_spawn_float("+%d" % int(e.get("amount", 0)), pos2, UIKit.GREEN, 32)
			"core_guarded":
				_show_banner("先清完妖军，核心才会解除结界！", UIKit.TEXT, 1.3, 42)
			"core_exposed":
				_show_banner("敌方核心结界破碎！", UIKit.GOLD, 1.2, 50)
				AudioManager.play_sfx("ready")
			"core_damaged":
				if not bool(e.get("overtime", false)):
					var pos3 := _enemy_panel.get_global_rect().get_center() + Vector2(float(randi_range(-160, 160)), -20)
					_spawn_float("-%d" % int(e.get("amount", 0)), pos3, UIKit.GOLD, 42)
					_flash_panel(_enemy_panel, Color(1.5, 1.25, 0.6))
				else:
					var pos3b := _enemy_panel.get_global_rect().get_center()
					_spawn_float("神罚 -%d" % int(e.get("amount", 0)), pos3b, UIKit.PURPLE, 36)
			"god_damaged":
				var pos4 := _god_panel.get_global_rect().get_center() + Vector2(0, -70)
				_spawn_float("主神 -%d" % int(e.get("amount", 0)), pos4, UIKit.RED, 44)
				_flash_panel(_god_panel, Color(1.6, 0.5, 0.5))
				AudioManager.play_sfx("hit")
				_shake_screen(12.0)
				UIKit.vibrate(50)
			"god_healed":
				var pos5 := _god_panel.get_global_rect().get_center() + Vector2(0, -70)
				_spawn_float("主神 +%d" % int(e.get("amount", 0)), pos5, UIKit.GREEN, 42)
			"shield_gained":
				var pos6 := _slot_center(int(e.get("lane", 1)), int(e.get("side", 0)), int(e.get("slot", -1)))
				_spawn_float("盾+%d" % int(e.get("amount", 0)), pos6 + Vector2(0, -10), Color("#8fd0ff"), 30)
			"relic_triggered":
				_show_banner("凤凰羽 · 涅槃重生！", UIKit.GOLD, 1.6, 56)
			"awakening_ready":
				_show_banner("觉醒已就绪！", UIKit.GOLD, 1.1, 48)
				AudioManager.play_sfx("ready")
			"awakening_cast":
				_show_banner("%s · %s！" % [str(god.name), str(e.get("name", "觉醒"))], UIKit.GOLD, 1.6, 64)
				_spawn_big_emblem(str(e.get("emblem", "觉")), god_color)
				AudioManager.play_sfx("awaken")
				UIKit.vibrate(50)
			"boss_phase":
				_show_banner("魔像进入第 %d 阶段！" % int(e.get("phase", 2)), UIKit.RED, 1.5, 56)
				AudioManager.play_sfx("boss")
				_shake_screen(14.0)
				UIKit.vibrate(70)
			"boss_skill":
				var kind := str(e.get("kind", ""))
				if kind == "aoe":
					_show_banner("混沌重击！", UIKit.RED, 1.0, 50)
					_shake_screen(14.0)
					UIKit.vibrate(70)
				elif kind == "aoe_empty":
					_show_banner("混沌重击落空，主神受创！", UIKit.RED, 1.2, 46)
					_shake_screen(14.0)
					UIKit.vibrate(70)
				elif kind == "rift":
					_show_banner("混沌裂隙！", UIKit.RED, 1.4, 56)
					_shake_screen(16.0)
					UIKit.vibrate(80)
				elif kind == "summon":
					_show_banner("魔像召唤了小妖！", UIKit.ORANGE, 0.9, 44)
			"overtime_started":
				_show_banner("神罚降临！双方持续流失生命", UIKit.PURPLE, 1.6, 46)
			"battle_ended":
				if bool(e.get("victory", false)):
					_show_banner("战 斗 胜 利 ！", UIKit.GOLD, 2.0, 76)
					AudioManager.play_sfx("win")
					UIKit.vibrate(90)
				else:
					_show_banner("战 斗 失 败 …", UIKit.RED, 2.2, 72)
					AudioManager.play_sfx("lose")
					UIKit.vibrate(120)


func _slot_center(lane: int, side: int, slot: int) -> Vector2:
	if lane < 0 or lane >= _slot_panels.size():
		lane = 1
	var panels: Array = _slot_panels[lane][clampi(side, 0, 1)]
	if slot >= 0 and slot < panels.size():
		return (panels[slot] as Control).get_global_rect().get_center()
	return (_lane_panels[lane] as Control).get_global_rect().get_center()


func _spawn_float(text: String, pos: Vector2, color: Color, font_size: int = 34) -> void:
	var l := UIKit.label(text, font_size, color, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.1, 0.9))
	l.add_theme_constant_override("outline_size", 7)
	l.custom_minimum_size = Vector2(140, 0)
	l.position = pos + Vector2(-70 + float(randi_range(-14, 14)), -30)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(l)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(l, "position:y", l.position.y - 86.0, 0.85).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.4)
	tw.chain().tween_callback(l.queue_free)


func _show_banner(text: String, color: Color, hold: float = 1.2, font_size: int = 58) -> void:
	if _banner_label == null:
		return
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.add_theme_font_size_override("font_size", font_size)
	_banner_label.modulate.a = 1.0
	_banner_tween = create_tween()
	_banner_tween.tween_interval(hold)
	_banner_tween.tween_property(_banner_label, "modulate:a", 0.0, 0.4)


func _flash_panel(panel: Control, flash_color: Color) -> void:
	panel.modulate = flash_color
	var tw := create_tween()
	tw.tween_property(panel, "modulate", Color.WHITE, 0.35)


func _shake_screen(strength: float = 10.0) -> void:
	if _shake_tween != null and _shake_tween.is_valid():
		_shake_tween.kill()
	_shake_tween = null
	if _content_margin == null:
		return
	_content_margin.position = Vector2.ZERO
	# 设置中可关闭屏幕震动（无障碍/省电流畅优先）
	if not bool(SaveManager.get_setting("screen_shake", true)):
		return
	_shake_tween = create_tween()
	var steps := 5
	for i in range(steps):
		var decay := 1.0 - float(i) / float(steps)
		var offset := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * strength * decay
		_shake_tween.tween_property(_content_margin, "position", offset, 0.045)
	_shake_tween.tween_property(_content_margin, "position", Vector2.ZERO, 0.06)


func _spawn_big_emblem(text: String, color: Color) -> void:
	var em := UIKit.emblem(text, color, 220, 110, UIKit.GOLD)
	em.position = Vector2(430, 520)
	em.pivot_offset = Vector2(110, 110)
	em.modulate.a = 0.0
	_ignore_mouse_recursive(em)
	_fx_layer.add_child(em)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(em, "modulate:a", 0.92, 0.18)
	tw.tween_property(em, "scale", Vector2(1.25, 1.25), 1.0).from(Vector2(0.6, 0.6)).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(em, "modulate:a", 0.0, 0.4).set_delay(0.75)
	tw.chain().tween_callback(em.queue_free)


# ============================================================
# 暂停 & 教学
# ============================================================

func _overlay_base(layer_id: int) -> Dictionary:
	var layer := CanvasLayer.new()
	layer.layer = layer_id
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.08, 0.78)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	return {"layer": layer, "root": root, "center": center}


func _on_pause_pressed(auto_paused: bool = false) -> void:
	if _ended or _paused:
		return
	if _tutorial_open:
		return
	_paused = true
	_cancel_drag()
	var base := _overlay_base(70)
	_pause_layer = base.layer as CanvasLayer
	var center: CenterContainer = base.center
	var panel := UIKit.panel(UIKit.PANEL, 32, UIKit.PANEL_BORDER, 34, 30)
	panel.custom_minimum_size.x = 800
	center.add_child(panel)
	var v := UIKit.vbox(20)
	panel.add_child(v)
	v.add_child(UIKit.label("战斗已自动暂停" if auto_paused else "战斗暂停", 54, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	if auto_paused:
		v.add_child(UIKit.wrap_label("检测到应用切到后台，战斗已自动暂停。", 26, UIKit.ORANGE, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.wrap_label("当前战斗进度会自动保留。返回主菜单后，可以从主菜单点击「继续试炼」重新挑战本场战斗。", 28, UIKit.TEXT_DIM, 0.0, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UIKit.gap(6))
	var resume_btn := UIKit.button("继续战斗", UIKit.GOLD, UIKit.DARK_TEXT, 36, 100)
	resume_btn.pressed.connect(_resume_from_pause)
	v.add_child(resume_btn)
	var exit_btn := UIKit.button("保存并返回主菜单", Color("#465184"), UIKit.TEXT, 32, 94)
	exit_btn.pressed.connect(func():
		RunManager.save()
		SceneRouter.goto("main_menu")
	)
	v.add_child(exit_btn)


func _resume_from_pause() -> void:
	if _pause_layer != null and is_instance_valid(_pause_layer):
		_pause_layer.queue_free()
	_pause_layer = null
	_paused = false


## 系统返回键：战斗中弹暂停，暂停中则恢复；引导期间与结算后忽略，避免误退出。
func handle_back_request() -> bool:
	if _ended or _tutorial_open:
		return true
	if _paused:
		_resume_from_pause()
	else:
		_on_pause_pressed()
	return true


func _show_tutorial() -> void:
	_tutorial_open = true
	_tut_page = 0
	_tutorial_layer = CanvasLayer.new()
	_tutorial_layer.layer = 80
	add_child(_tutorial_layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_tutorial_layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0.03, 0.03, 0.08, 0.8)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var panel := UIKit.panel(UIKit.PANEL, 32, UIKit.GOLD.darkened(0.2), 34, 30)
	panel.custom_minimum_size.x = 860
	center.add_child(panel)
	var v := UIKit.vbox(18)
	panel.add_child(v)

	v.add_child(UIKit.label("新 手 引 导", 30, UIKit.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER))
	_tut_emblem_box = UIKit.vbox(0)
	_tut_emblem_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(_tut_emblem_box)
	_tut_emblem = UIKit.emblem("牌", Color("#4a6bd8"), 130, 66)
	_tut_emblem_box.add_child(_tut_emblem)
	_tut_title = UIKit.label("", 44, UIKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	v.add_child(_tut_title)
	_tut_text = UIKit.wrap_label("", 32, UIKit.TEXT, 0.0, HORIZONTAL_ALIGNMENT_CENTER)
	_tut_text.custom_minimum_size.y = 200
	v.add_child(_tut_text)
	_tut_next_btn = UIKit.button("下一步", UIKit.GOLD, UIKit.DARK_TEXT, 38, 104)
	_tut_next_btn.pressed.connect(_on_tutorial_next)
	v.add_child(_tut_next_btn)
	var skip_btn := UIKit.button("跳过引导", Color("#3a4270"), UIKit.TEXT_DIM, 28, 78)
	skip_btn.pressed.connect(_close_tutorial)
	v.add_child(skip_btn)
	_tut_apply_page()


func _tut_apply_page() -> void:
	var pages := [
		{"title": "拖拽出牌", "text": "按住下方手牌，拖到上、中、下任意一条战线松手即可出牌。\n能量会随时间自动恢复，出牌需要消耗能量。", "emblem": "牌", "color": Color("#4a6bd8")},
		{"title": "三路自动战斗", "text": "三条战线各自自动交战：前排先接战，远程单位在后排也能攻击。\n普通战斗中清完全部波次后敌方核心会解除结界，击破核心（或 Boss）即可获胜；主神生命归零则失败。", "emblem": "战", "color": Color("#c0563b")},
		{"title": "主神觉醒", "text": "我方造成伤害、击杀敌人或主神受伤都会积攒觉醒槽。\n觉醒槽满 100 后，点击「释放觉醒」发动主神技，扭转战局！", "emblem": str(god.get("awakening", {}).get("emblem", "觉")), "color": god_color},
	]
	var page: Dictionary = pages[clampi(_tut_page, 0, pages.size() - 1)]
	_tut_title.text = str(page.title)
	_tut_text.text = str(page.text)
	_tut_emblem_box.remove_child(_tut_emblem)
	_tut_emblem.queue_free()
	_tut_emblem = UIKit.emblem(str(page.emblem), page.color, 130, 66)
	_tut_emblem_box.add_child(_tut_emblem)
	_tut_next_btn.text = "开始战斗" if _tut_page >= pages.size() - 1 else "下一步"


func _on_tutorial_next() -> void:
	if _tut_page >= 2:
		_close_tutorial()
		return
	_tut_page += 1
	_tut_apply_page()


func _close_tutorial() -> void:
	if _tutorial_layer != null:
		_tutorial_layer.queue_free()
		_tutorial_layer = null
	_tutorial_open = false
	SaveManager.mark_tutorial_done()
