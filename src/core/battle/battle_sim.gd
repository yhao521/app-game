class_name BattleSim
extends RefCounted
## 三路排队自动战斗模拟器（纯逻辑，不依赖场景树，可复现、可单测）。
##
## 使用方式：
##   var sim := BattleSim.new()
##   sim.setup(data, config)
##   sim.play_card(hand_index, lane)
##   sim.tick()  # 每 0.5 秒调用一次
## 表现层通过 drain_events() 获取本拍发生的所有事件用于播放动画与飘字。

const SIDE_PLAYER := 0
const SIDE_ENEMY := 1
const LANE_KEYS := ["player", "enemy"]
const LANE_COUNT := 3

# ---- 输入数据 ----
var data: Dictionary = {}
var balance: Dictionary = {}
var cfg: Dictionary = {}
var encounter: Dictionary = {}
var god: Dictionary = {}

# ---- 随机与时间 ----
var rng := RandomNumberGenerator.new()
var tick_index := 0

# ---- 主神 / 敌方核心 ----
var player_hp := 100
var player_max_hp := 100
var enemy_hp := 30
var enemy_max_hp := 30

# ---- 牌局资源 ----
var lanes: Array = []
var energy := 4
var max_energy := 10
var hand: Array = []
var draw_pile: Array = []
var discard_pile: Array = []
var energy_timer := 0
var draw_timer := 0

# ---- 觉醒 ----
var awakening_charge := 0.0
var awakening_max := 100.0
var awakening_ready := false
var _casting_awakening := false

# ---- 遗物钩子 ----
var relic_hooks: Dictionary = {}
var first_unit_bonus := 0
var first_unit_bonus_lanes: Array = [true, true, true]
var phoenix_available := false
var phoenix_used := false

# ---- Boss ----
var boss_active := false
var boss_cfg: Dictionary = {}
var boss_phases: Array = []
var boss_phase := 0
var boss_attack_timer := 0
var boss_summon_timer := 0
var boss_aoe_timer := 0
var boss_action_index := 0

# ---- 波次 ----
var waves: Array = []
var wave_index := 0
var spawn_queue: Array = []
# 普通/精英战：波次全部清空之前，敌方核心受结界守护，无法被直接攻击
var core_exposed := false
var _guard_hint_shown := false

# ---- 超时 ----
var overtime_active := false
var overtime_timer := 0
var overtime_start := 600

# ---- 结果与统计 ----
var finished := false
var victory := false
var events: Array = []
var next_uid := 1
var stats: Dictionary = {}

# ============================================================
# 初始化
# ============================================================

func setup(p_data: Dictionary, p_cfg: Dictionary) -> void:
	data = p_data
	balance = data.balance
	cfg = p_cfg
	encounter = data.chapter.encounters[cfg.encounter_id]
	god = data.gods[cfg.god_id]
	rng.seed = int(cfg.get("seed", 1))

	lanes = [
		{"player": [], "enemy": []},
		{"player": [], "enemy": []},
		{"player": [], "enemy": []},
	]

	# 遗物钩子汇总
	relic_hooks = {}
	for relic_id in cfg.get("relics", []):
		var relic: Dictionary = data.relics.get(relic_id, {})
		for hook in relic.get("hooks", []):
			relic_hooks[hook.type] = float(relic_hooks.get(hook.type, 0.0)) + float(hook.get("value", 0))

	# 主神生命
	player_max_hp = int(cfg.get("god_max_hp", god.hp))
	player_hp = clampi(int(cfg.get("god_hp", player_max_hp)), 1, player_max_hp)

	# 敌方核心 / Boss
	enemy_max_hp = int(encounter.get("core_hp", 30))
	boss_active = encounter.has("boss")
	if boss_active:
		boss_cfg = encounter.boss
		boss_phases = boss_cfg.get("phases", [])
		enemy_max_hp = max(1, int(round(enemy_max_hp * (1.0 + _hook_sum("boss_hp_mult")))))
		boss_phase = 0
		if not boss_phases.is_empty():
			boss_attack_timer = int(boss_phases[0].get("attack_interval", 8))
			boss_summon_timer = int(boss_phases[0].get("summon_interval", 8))
			boss_aoe_timer = 10
	else:
		enemy_max_hp = max(1, int(round(enemy_max_hp * (1.0 + _hook_sum("enemy_hp_mult")))))
	enemy_hp = enemy_max_hp

	# 牌库
	var deck: Array = cfg.get("deck", []).duplicate()
	_shuffle(deck)
	draw_pile = deck
	hand = []
	discard_pile = []

	max_energy = int(balance.energy.max)
	energy = mini(max_energy, int(balance.energy.start) + int(_hook_sum("battle_start_energy")))
	energy_timer = 0
	draw_timer = 0
	_draw_cards(int(balance.hand.start) + int(_hook_sum("battle_start_draw")))

	# 觉醒
	awakening_max = float(balance.awakening.max)
	awakening_charge = 0.0
	awakening_ready = false

	# 其他战斗钩子
	first_unit_bonus = int(_hook_sum("war_horn"))
	first_unit_bonus_lanes = [true, true, true]
	phoenix_available = _hook_sum("phoenix_feather") > 0
	phoenix_used = false

	# 波次（按 tick 排序）
	waves = encounter.get("waves", []).duplicate()
	waves.sort_custom(func(a, b): return int(a.get("tick", 0)) < int(b.get("tick", 0)))
	wave_index = 0
	spawn_queue = []
	core_exposed = false
	_guard_hint_shown = false
	core_exposed = not core_guarded()

	# 超时
	overtime_start = int(balance.overtime.start_tick)
	overtime_active = false
	overtime_timer = 0

	finished = false
	victory = false
	events = []
	next_uid = 1
	stats = {
		"damage_dealt": 0, "kills": 0, "units_played": 0, "cards_played": 0,
		"god_damage_taken": 0, "awakening_casts": 0, "ticks": 0,
	}


func _hook_sum(type: String) -> float:
	return float(relic_hooks.get(type, 0.0))


func _shuffle(arr: Array) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp


func _emit(type: String, payload: Dictionary = {}) -> void:
	var e := payload.duplicate()
	e["type"] = type
	events.append(e)


func drain_events() -> Array:
	var out := events
	events = []
	return out


## 敌方核心是否处于结界守护：普通/精英战中还有未出场或未清完的波次时核心不可被攻击。
## Boss 战没有波次结界，Boss 本体始终可以攻击。
func core_guarded() -> bool:
	if boss_active:
		return false
	if wave_index < waves.size() or not spawn_queue.is_empty():
		return true
	for lane in range(LANE_COUNT):
		for u in _units(lane, SIDE_ENEMY):
			if u.alive and u.hp > 0:
				return true
	return false


## 结界外还剩多少“波”（含当前已出场但尚未清完的一波），用于界面提示。
func guard_waves_left() -> int:
	if boss_active:
		return 0
	var n := waves.size() - wave_index
	if not spawn_queue.is_empty():
		n += 1
	for lane in range(LANE_COUNT):
		var alive_here := false
		for u in _units(lane, SIDE_ENEMY):
			if u.alive and u.hp > 0:
				alive_here = true
				break
		if alive_here:
			n += 1
			break
	return maxi(0, n)


func _refresh_guard() -> void:
	if core_exposed:
		return
	if not core_guarded():
		core_exposed = true
		_emit("core_exposed", {})


# ============================================================
# 玩家操作
# ============================================================

func can_play_card(hand_index: int, lane: int) -> bool:
	if finished or lane < 0 or lane >= LANE_COUNT:
		return false
	if hand_index < 0 or hand_index >= hand.size():
		return false
	var card: Dictionary = data.cards.get(hand[hand_index], {})
	if card.is_empty():
		return false
	if energy < int(card.cost):
		return false
	if card.type == "unit" and _units(lane, SIDE_PLAYER).size() >= int(balance.lane_capacity):
		return false
	return true


func play_card(hand_index: int, lane: int) -> bool:
	if not can_play_card(hand_index, lane):
		return false
	var card_id: String = hand[hand_index]
	var card: Dictionary = data.cards[card_id]
	energy -= int(card.cost)
	hand.remove_at(hand_index)
	discard_pile.append(card_id)
	stats.cards_played += 1
	_emit("card_played", {"card_id": card_id, "name": card.name, "emblem": card.emblem, "lane": lane, "card_type": card.type})

	if card.type == "unit":
		var tpl: Dictionary = card.unit.duplicate(true)
		tpl["name"] = card.name
		tpl["short_name"] = card.get("short_name", card.name)
		tpl["emblem"] = card.emblem
		var u := _make_unit(tpl, SIDE_PLAYER, lane, false)
		u.template_id = card_id
		u.source_card_id = card_id
		if first_unit_bonus > 0 and first_unit_bonus_lanes[lane]:
			first_unit_bonus_lanes[lane] = false
			u.atk += first_unit_bonus
		_append_unit(u)
		stats.units_played += 1
		if not u.on_deploy.is_empty():
			_apply_effects(u.on_deploy, {"side": SIDE_PLAYER, "lane": lane, "source": u})
	else:
		_apply_effects(card.get("effects", []), {"side": SIDE_PLAYER, "lane": lane, "source": null})

	_cleanup_all_lanes()
	_refresh_guard()
	_check_end()
	return true


func activate_awakening() -> bool:
	if finished or not awakening_ready or _casting_awakening:
		return false
	awakening_ready = false
	_casting_awakening = true
	awakening_charge = 0.0
	stats.awakening_casts += 1
	_emit("awakening_cast", {
		"god_id": god.id, "name": god.awakening.name,
		"emblem": god.awakening.get("emblem", god.emblem),
	})
	_apply_effects(god.awakening.get("effects", []), {"side": SIDE_PLAYER, "lane": 1, "source": null})
	_cleanup_all_lanes()
	_casting_awakening = false
	_refresh_guard()
	_check_end()
	return true


# ============================================================
# 每拍推进
# ============================================================

func tick() -> void:
	if finished:
		return
	tick_index += 1
	_tick_resources()
	_tick_combat()
	_check_end()
	if finished:
		return
	_tick_boss()
	_check_end()
	if finished:
		return
	_tick_waves()
	_tick_overtime()
	_refresh_guard()
	_check_end()


func _tick_resources() -> void:
	energy_timer += 1
	if energy_timer >= int(balance.energy.regen_interval_ticks):
		energy_timer = 0
		energy = mini(max_energy, energy + 1)
	draw_timer += 1
	if draw_timer >= int(balance.hand.draw_interval_ticks):
		draw_timer = 0
		_draw_cards(1)


func _tick_combat() -> void:
	for lane in range(LANE_COUNT):
		# 统一递减攻击计时与治疗计时
		for side in range(2):
			for u in _units(lane, side):
				if u.timer > 0:
					u.timer -= 1
				if u.has_kw("heal"):
					u.heal_timer -= 1
					if u.heal_timer <= 0:
						u.heal_timer = u.heal_interval
						_do_heal(u)
		if _act_side(lane, SIDE_PLAYER):
			return
		if _act_side(lane, SIDE_ENEMY):
			return


func _act_side(lane: int, side: int) -> bool:
	var key: String = LANE_KEYS[side]
	var snapshot: Array = _units(lane, side).duplicate()
	for u in snapshot:
		if not u.alive:
			continue
		var arr: Array = _units(lane, side)
		if not arr.has(u):
			continue
		var opp: Array = _units(lane, 1 - side)
		var is_front: bool = arr[0] == u
		var can_reach: bool = is_front or u.has_kw("ranged")
		if opp.size() > 0:
			if not can_reach or u.timer > 0:
				continue
			_attack_unit(u, opp[0], lane)
		else:
			if u.timer > 0:
				continue
			# 敌方核心受结界守护时我方单位原地待命（保留攻击计时，结界解除后立刻出手）
			if side == SIDE_PLAYER and core_guarded():
				if not _guard_hint_shown:
					_guard_hint_shown = true
					_emit("core_guarded", {})
				continue
			_attack_core(u, lane)
		u.timer = u.attack_interval
		_cleanup_all_lanes()
		_check_end()
		if finished:
			return true
	return false


func _unit_damage(u: UnitState) -> int:
	var bonus := 0
	if u.side == SIDE_PLAYER:
		bonus = int(_hook_sum("player_attack_bonus"))
	return max(1, u.atk + bonus)


func _attack_unit(u: UnitState, target: UnitState, lane: int) -> void:
	_emit("unit_attacked", {
		"lane": lane, "side": u.side, "slot": _slot_of(u),
		"target_uid": target.uid, "ranged": u.has_kw("ranged"),
	})
	var dmg := _unit_damage(u)
	var splash: bool = u.has_kw("splash") or u.splash_buff > 0
	_deal_damage(target, dmg, u.side, true)

	# 溅射：命中目标身后的同路敌人
	if splash:
		if u.side == SIDE_PLAYER and u.splash_buff > 0:
			u.splash_buff -= 1
		var arr: Array = _units(lane, 1 - u.side)
		var idx := arr.find(target)
		if idx >= 0 and idx + 1 < arr.size():
			_deal_damage(arr[idx + 1], int(floor(dmg * float(balance.splash_ratio))), u.side, true)

	# 连击：追加一次 50% 伤害，目标阵亡则顺延到下一名敌人
	if u.has_kw("combo"):
		var second: UnitState = null
		if target.alive and target.hp > 0:
			second = target
		else:
			for cand in _units(lane, 1 - u.side):
				if cand.alive and cand.hp > 0:
					second = cand
					break
		if second != null:
			_deal_damage(second, int(floor(dmg * float(balance.combo_ratio))), u.side, true)


func _attack_core(u: UnitState, lane: int) -> void:
	if u.side == SIDE_PLAYER:
		var dmg := _unit_damage(u)
		enemy_hp = max(0, enemy_hp - dmg)
		stats.damage_dealt += dmg
		_add_awakening(float(dmg) * float(balance.awakening.per_damage))
		_emit("core_damaged", {
			"lane": lane, "side": u.side, "slot": _slot_of(u),
			"amount": dmg, "hp": enemy_hp, "max_hp": enemy_max_hp, "boss": boss_active,
		})
	else:
		var dmg_enemy: int = max(1, u.atk)
		_emit("unit_attacked", {
			"lane": lane, "side": SIDE_ENEMY, "slot": _slot_of(u),
			"target_uid": -1, "ranged": u.has_kw("ranged"), "target": "god",
		})
		_damage_god(dmg_enemy)


func _do_heal(u: UnitState) -> void:
	var arr: Array = _units(u.lane, u.side)
	var best: UnitState = null
	var best_ratio := 2.0
	for a in arr:
		if not a.alive:
			continue
		var ratio := float(a.hp) / float(max(1, a.max_hp))
		if ratio < best_ratio:
			best_ratio = ratio
			best = a
	if best != null:
		_heal_unit(best, max(1, u.heal_power))


func _heal_unit(target: UnitState, amount: int) -> int:
	if target == null or not target.alive or amount <= 0:
		return 0
	var actual: int = min(amount, target.max_hp - target.hp)
	if actual <= 0:
		return 0
	target.hp += actual
	_emit("unit_healed", {
		"lane": target.lane, "side": target.side, "slot": _slot_of(target),
		"uid": target.uid, "amount": actual, "hp": target.hp,
	})
	return actual


func _heal_god(amount: int) -> void:
	if amount <= 0 or player_hp <= 0:
		return
	var before := player_hp
	player_hp = mini(player_max_hp, player_hp + amount)
	var healed := player_hp - before
	if healed > 0:
		_emit("god_healed", {"amount": healed, "hp": player_hp, "max_hp": player_max_hp})


func _damage_god(amount: int) -> void:
	if amount <= 0 or player_hp <= 0:
		return
	if player_hp - amount <= 0 and phoenix_available and not phoenix_used:
		phoenix_used = true
		player_hp = max(1, int(ceil(player_max_hp * 0.2)))
		_emit("relic_triggered", {
			"relic_id": "phoenix_feather", "name": "凤凰羽", "emblem": "羽",
			"hp": player_hp, "text": "涅槃重生！",
		})
		return
	player_hp = max(0, player_hp - amount)
	stats.god_damage_taken += amount
	_add_awakening(float(amount) * float(balance.awakening.per_god_damage))
	_emit("god_damaged", {"amount": amount, "hp": player_hp, "max_hp": player_max_hp})


func _add_awakening(amount: float) -> void:
	if _casting_awakening or amount <= 0.0:
		return
	var mult := 1.0 + _hook_sum("awakening_charge_mult")
	awakening_charge = min(awakening_max, awakening_charge + amount * mult)
	if awakening_charge >= awakening_max and not awakening_ready:
		awakening_ready = true
		_emit("awakening_ready", {})


func _deal_damage(target: UnitState, amount: int, source_side: int, allow_charge: bool) -> void:
	if target == null or not target.alive or amount <= 0:
		return
	var dmg := amount
	var absorbed := 0
	if target.shield > 0:
		absorbed = mini(target.shield, dmg)
		target.shield -= absorbed
		dmg -= absorbed
	# 溢出伤害不计入统计与觉醒充能，只按目标实际损失的生命计算
	var hp_before := target.hp
	target.hp -= dmg
	var hp_loss: int = mini(dmg, max(0, hp_before))
	if source_side == SIDE_PLAYER and hp_loss > 0:
		stats.damage_dealt += hp_loss
		if allow_charge:
			_add_awakening(float(hp_loss) * float(balance.awakening.per_damage))
	_emit("damage_dealt", {
		"lane": target.lane, "side": target.side, "slot": _slot_of(target),
		"target_uid": target.uid, "amount": dmg, "hp_loss": hp_loss, "absorbed": absorbed,
		"hp": max(0, target.hp), "casting": _casting_awakening,
	})
	if target.hp <= 0 and target.alive:
		target.alive = false
		if source_side == SIDE_PLAYER:
			stats.kills += 1
			if allow_charge:
				_add_awakening(float(balance.awakening.per_kill))


# ============================================================
# 效果解析
# ============================================================

func _apply_effects(effects: Array, ctx: Dictionary) -> void:
	for eff in effects:
		if finished:
			break
		_apply_effect(eff, ctx)


func _apply_effect(eff: Dictionary, ctx: Dictionary) -> void:
	var side: int = int(ctx.get("side", SIDE_PLAYER))
	var ctx_lane: int = int(ctx.get("lane", 1))
	var allow_charge: bool = not bool(ctx.get("no_charge", false))
	var opp_key: String = LANE_KEYS[1 - side]
	var own_key: String = LANE_KEYS[side]
	var etype: String = str(eff.get("type", ""))

	match etype:
		"damage_front":
			var amount := int(eff.get("amount", 0))
			for l in _resolve_lanes(eff.get("lane", "target"), ctx_lane):
				for target in _units(l, 1 - side):
					if target.alive and target.hp > 0:
						_emit("effect_burst", {"lane": l, "side": 1 - side, "effect": "damage"})
						_deal_damage(target, amount, side, allow_charge)
						break
		"damage_all_enemies":
			var amount2 := int(eff.get("amount", 0))
			for l in range(LANE_COUNT):
				for target in _units(l, 1 - side).duplicate():
					if target.alive and target.hp > 0:
						_deal_damage(target, amount2, side, allow_charge)
			_emit("effect_burst", {"lane": -1, "side": 1 - side, "effect": "storm"})
		"heal_lane_allies":
			var amount3 := int(eff.get("amount", 0))
			for l in _resolve_lanes(eff.get("lane", "same"), ctx_lane):
				for ally in _units(l, side).duplicate():
					if ally.alive:
						_heal_unit(ally, amount3)
		"shield_lane_allies":
			var amount4 := int(eff.get("amount", 0))
			for l in _resolve_lanes(eff.get("lane", "same"), ctx_lane):
				for ally in _units(l, side):
					if ally.alive:
						ally.shield += amount4
						_emit("shield_gained", {
							"lane": ally.lane, "side": side, "slot": _slot_of(ally),
							"uid": ally.uid, "amount": amount4, "shield": ally.shield,
						})
		"heal_god":
			if side == SIDE_PLAYER:
				_heal_god(int(eff.get("amount", 0)))
		"heal_god_percent":
			if side == SIDE_PLAYER:
				_heal_god(int(ceil(float(player_max_hp) * float(eff.get("value", 0.0)))))
		"buff_lane_atk":
			var amount5 := int(eff.get("amount", 0))
			for l in _resolve_lanes(eff.get("lane", "same"), ctx_lane):
				for ally in _units(l, side):
					if ally.alive:
						ally.atk += amount5
						_emit("unit_buffed", {
							"lane": ally.lane, "side": side, "slot": _slot_of(ally),
							"uid": ally.uid, "atk": ally.atk,
						})
		"buff_splash_all":
			var charges := int(eff.get("value", 1))
			for l in range(LANE_COUNT):
				for ally in _units(l, side):
					if ally.alive:
						ally.splash_buff = max(ally.splash_buff, charges)
						_emit("unit_buffed", {
							"lane": ally.lane, "side": side, "slot": _slot_of(ally),
							"uid": ally.uid, "atk": ally.atk,
						})
		"summon":
			var unit_id: String = str(eff.get("unit_id", ""))
			var tpl: Dictionary = data.units.get(unit_id, {})
			if tpl.is_empty():
				return
			var count := int(eff.get("count", 1))
			for l in _resolve_lanes(eff.get("lane", "same"), ctx_lane):
				for _i in range(count):
					_spawn(side, l, tpl, true)
		"draw":
			if side == SIDE_PLAYER:
				_draw_cards(int(eff.get("count", 1)))
		"gain_energy":
			if side == SIDE_PLAYER:
				energy = mini(max_energy, energy + int(eff.get("amount", 0)))
		_:
			push_warning("BattleSim: 未知效果类型 %s" % etype)


func _resolve_lanes(spec, ctx_lane: int) -> Array:
	if typeof(spec) == TYPE_INT or typeof(spec) == TYPE_FLOAT:
		return [clampi(int(spec), 0, LANE_COUNT - 1)]
	match str(spec):
		"same", "target":
			if ctx_lane < 0 or ctx_lane >= LANE_COUNT:
				return [1]
			return [ctx_lane]
		"all":
			return [0, 1, 2]
		"random":
			return [rng.randi_range(0, LANE_COUNT - 1)]
		_:
			return [clampi(ctx_lane, 0, LANE_COUNT - 1)]


# ============================================================
# 单位生成与清理
# ============================================================

func _make_unit(tpl: Dictionary, side: int, lane: int, is_summon: bool) -> UnitState:
	var u := UnitState.new()
	u.uid = next_uid
	next_uid += 1
	u.template_id = str(tpl.get("id", ""))
	u.name = str(tpl.get("name", "未知"))
	u.short_name = str(tpl.get("short_name", u.name))
	u.emblem = str(tpl.get("emblem", "?"))
	u.side = side
	u.lane = lane
	u.max_hp = max(1, int(tpl.get("hp", 1)))
	u.hp = u.max_hp
	u.atk = max(1, int(tpl.get("atk", 1)))
	u.attack_interval = max(1, int(tpl.get("attack_interval", 4)))
	u.keywords = tpl.get("keywords", []).duplicate()
	u.shield = int(tpl.get("shield", 0))
	u.heal_power = int(tpl.get("heal_power", u.atk))
	u.heal_interval = maxi(1, int(tpl.get("heal_interval", balance.heal_interval_ticks)))
	u.heal_timer = u.heal_interval
	u.on_deploy = tpl.get("on_deploy", [])
	u.on_death = tpl.get("on_death", [])
	u.is_summon = is_summon
	u.timer = u.attack_interval
	if u.has_kw("swift"):
		u.timer = int(ceil(float(u.attack_interval) / 2.0))
	# 敌方单位生命受「泰坦枷锁」影响
	if side == SIDE_ENEMY:
		var mult := 1.0 + _hook_sum("enemy_hp_mult")
		u.max_hp = max(1, int(round(float(u.max_hp) * mult)))
		u.hp = u.max_hp
	return u


func _append_unit(u: UnitState) -> void:
	_units(u.lane, u.side).append(u)
	_emit("unit_deployed", {
		"uid": u.uid, "lane": u.lane, "side": u.side, "slot": _slot_of(u),
		"name": u.name, "short_name": u.short_name, "emblem": u.emblem,
		"hp": u.hp, "max_hp": u.max_hp, "atk": u.atk, "shield": u.shield,
		"keywords": u.keywords.duplicate(), "is_summon": u.is_summon,
	})


func _spawn(side: int, lane: int, tpl: Dictionary, is_summon: bool) -> UnitState:
	if _units(lane, side).size() >= int(balance.lane_capacity):
		return null
	var u := _make_unit(tpl, side, lane, is_summon)
	_append_unit(u)
	return u


func _cleanup_all_lanes() -> void:
	var guard := 0
	while guard < 12:
		guard += 1
		var dead_list: Array = []
		for lane in range(LANE_COUNT):
			for side in range(2):
				var arr: Array = _units(lane, side)
				var i := 0
				while i < arr.size():
					var u: UnitState = arr[i]
					if not u.alive or u.hp <= 0:
						u.alive = false
						dead_list.append({"unit": u, "slot": i})
						arr.remove_at(i)
					else:
						i += 1
		if dead_list.is_empty():
			break
		for d in dead_list:
			var du: UnitState = d.unit
			_emit("unit_died", {
				"lane": du.lane, "side": du.side, "slot": d.slot,
				"uid": du.uid, "name": du.name, "emblem": du.emblem,
			})
			if not du.on_death.is_empty():
				_apply_effects(du.on_death, {"side": du.side, "lane": du.lane, "source": du})


# ============================================================
# Boss 行为
# ============================================================

func _tick_boss() -> void:
	if not boss_active or finished or boss_phases.is_empty():
		return
	var pct := float(enemy_hp) / float(max(1, enemy_max_hp))
	var new_phase := 0
	for i in range(boss_phases.size()):
		if pct <= float(boss_phases[i].get("threshold", 1.0)) + 0.00001:
			new_phase = i
	if new_phase > boss_phase:
		boss_phase = new_phase
		_emit("boss_phase", {"phase": boss_phase + 1, "name": boss_cfg.get("name", "Boss")})
		if boss_phase == boss_phases.size() - 1:
			var rift := int(boss_cfg.get("rift_damage", 0))
			if rift > 0:
				_emit("boss_skill", {"kind": "rift", "lane": -1, "amount": rift})
				_damage_god(rift)
				if player_hp <= 0:
					return

	var ph: Dictionary = boss_phases[boss_phase]
	var atk_interval: int = max(1, int(ph.get("attack_interval", 8)))

	# 普通攻击：轮流攻击三路前排，该路无人则直接伤害主神
	boss_attack_timer = min(boss_attack_timer, atk_interval)
	boss_attack_timer -= 1
	if boss_attack_timer <= 0:
		boss_attack_timer = atk_interval
		_boss_attack()
		if finished or player_hp <= 0:
			return

	# 召唤小妖
	var summon_interval := int(ph.get("summon_interval", 0))
	if summon_interval > 0:
		boss_summon_timer = min(boss_summon_timer, summon_interval)
		boss_summon_timer -= 1
		if boss_summon_timer <= 0:
			boss_summon_timer = summon_interval
			_boss_summon(ph)

	# 范围重击
	var aoe_interval := int(ph.get("aoe_interval", 0))
	if aoe_interval > 0:
		boss_aoe_timer = min(boss_aoe_timer, aoe_interval)
		boss_aoe_timer -= 1
		if boss_aoe_timer <= 0:
			boss_aoe_timer = aoe_interval
			_boss_aoe(ph)


func _boss_attack() -> void:
	var lane := boss_action_index % LANE_COUNT
	boss_action_index += 1
	var p: Array = _units(lane, SIDE_PLAYER)
	_emit("boss_skill", {"kind": "attack", "lane": lane, "amount": int(boss_cfg.get("atk", 8))})
	if p.size() > 0:
		_emit("unit_attacked", {
			"lane": lane, "side": SIDE_ENEMY, "slot": -1,
			"target_uid": p[0].uid, "ranged": false, "from_boss": true,
		})
		_deal_damage(p[0], int(boss_cfg.get("atk", 8)), SIDE_ENEMY, false)
		_cleanup_all_lanes()
	else:
		_damage_god(int(boss_cfg.get("atk", 8)))


func _boss_summon(ph: Dictionary) -> void:
	var n := int(ph.get("summon_lanes", 1))
	var enemy_id := str(ph.get("summon_enemy", "imp"))
	var tpl: Dictionary = data.units.get(enemy_id, {})
	if tpl.is_empty():
		return
	var cap := int(balance.lane_capacity)
	var order: Array = []
	for k in range(LANE_COUNT):
		var l := (boss_action_index + k) % LANE_COUNT
		if _units(l, SIDE_ENEMY).size() < cap:
			order.append(l)
	_emit("boss_skill", {"kind": "summon", "lane": -1})
	for _i in range(n):
		if order.is_empty():
			for l in range(LANE_COUNT):
				if _units(l, SIDE_ENEMY).size() < cap:
					order.append(l)
		if order.is_empty():
			break
		var lane: int = order.pop_front()
		_spawn(SIDE_ENEMY, lane, tpl, true)


func _boss_aoe(ph: Dictionary) -> void:
	# 选择我方单位最多的一路释放范围重击
	var best_lane := -1
	var best_count := 0
	for l in range(LANE_COUNT):
		var c: int = _units(l, SIDE_PLAYER).size()
		if c > best_count:
			best_count = c
			best_lane = l
	var dmg := int(ph.get("aoe_damage", 0))
	if best_lane < 0:
		_emit("boss_skill", {"kind": "aoe_empty", "lane": -1, "amount": dmg})
		_damage_god(dmg)
		return
	_emit("boss_skill", {"kind": "aoe", "lane": best_lane, "amount": dmg})
	for u in _units(best_lane, SIDE_PLAYER).duplicate():
		if u.alive:
			_deal_damage(u, dmg, SIDE_ENEMY, false)
	_cleanup_all_lanes()


# ============================================================
# 波次与超时
# ============================================================

func _tick_waves() -> void:
	while wave_index < waves.size() and int(waves[wave_index].get("tick", 0)) <= tick_index:
		for sp in waves[wave_index].get("spawns", []):
			spawn_queue.append({"lane": int(sp.get("lane", 1)), "enemy": str(sp.get("enemy", "imp"))})
		wave_index += 1
	if spawn_queue.is_empty():
		return
	var cap := int(balance.lane_capacity)
	var remaining: Array = []
	for item in spawn_queue:
		var lane := int(item.lane)
		if _units(lane, SIDE_ENEMY).size() >= cap:
			for l in range(LANE_COUNT):
				if _units(l, SIDE_ENEMY).size() < cap:
					lane = l
					break
		if _units(lane, SIDE_ENEMY).size() < cap:
			var tpl: Dictionary = data.units.get(item.enemy, {})
			if not tpl.is_empty():
				_spawn(SIDE_ENEMY, lane, tpl, true)
		else:
			remaining.append(item)
	spawn_queue = remaining


func _tick_overtime() -> void:
	if finished or tick_index < overtime_start:
		return
	if not overtime_active:
		overtime_active = true
		_emit("overtime_started", {})
	overtime_timer += 1
	if overtime_timer >= int(balance.overtime.interval_ticks):
		overtime_timer = 0
		var dmg := int(balance.overtime.damage)
		enemy_hp = max(0, enemy_hp - dmg)
		_emit("core_damaged", {
			"lane": -1, "side": SIDE_PLAYER, "slot": -1,
			"amount": dmg, "hp": enemy_hp, "max_hp": enemy_max_hp, "boss": boss_active, "overtime": true,
		})
		_damage_god(dmg)


# ============================================================
# 抽牌与胜负
# ============================================================

func _draw_cards(count: int) -> void:
	var hand_max := int(balance.hand.max)
	for _i in range(count):
		if hand.size() >= hand_max:
			break
		if draw_pile.is_empty():
			if discard_pile.is_empty():
				break
			draw_pile = discard_pile
			discard_pile = []
			_shuffle(draw_pile)
		hand.append(draw_pile.pop_back())
		_emit("card_drawn", {})


func _check_end() -> void:
	if finished:
		return
	if enemy_hp <= 0:
		_finish(true)
	elif player_hp <= 0:
		_finish(false)


func _finish(win: bool) -> void:
	if finished:
		return
	finished = true
	victory = win
	stats.ticks = tick_index
	_emit("battle_ended", {
		"victory": win, "god_hp": player_hp, "enemy_hp": enemy_hp,
		"ticks": tick_index, "stats": stats.duplicate(),
	})


# ============================================================
# 查询辅助
# ============================================================

func _units(lane: int, side: int) -> Array:
	return lanes[lane][LANE_KEYS[side]]


func get_lane_units(lane: int, side: int) -> Array:
	return lanes[lane][LANE_KEYS[side]]


func _slot_of(u: UnitState) -> int:
	return _units(u.lane, u.side).find(u)
