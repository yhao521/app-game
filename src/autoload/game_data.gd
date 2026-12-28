extends Node
## 全局数据单例：加载并校验 data/ 目录下的所有 JSON 配置。

const DATA_DIR := "res://data/"

const VALID_KEYWORDS := ["ranged", "combo", "shield", "heal", "swift", "splash"]
const BATTLE_EFFECTS := [
	"damage_front", "damage_all_enemies", "heal_lane_allies", "shield_lane_allies",
	"heal_god", "heal_god_percent", "buff_lane_atk", "buff_splash_all",
	"summon", "draw", "gain_energy",
]
const EVENT_EFFECTS := ["heal", "damage", "gold", "random_relic", "random_card", "gamble"]
const RELIC_HOOKS := [
	"battle_start_energy", "player_attack_bonus", "battle_start_draw", "battle_gold_bonus",
	"awakening_charge_mult", "enemy_hp_mult", "boss_hp_mult", "shop_discount",
	"shop_free_refresh", "phoenix_feather", "war_horn", "node_heal",
]
const NODE_TYPES := ["battle", "elite", "event", "shop", "rest", "boss"]
const RARITIES := ["common", "rare", "epic"]

var balance: Dictionary = {}
var gods: Dictionary = {}       # id -> god
var god_order: Array = []       # 保持展示顺序
var cards: Dictionary = {}      # id -> card
var card_order: Array = []
var relics: Dictionary = {}     # id -> relic
var relic_order: Array = []
var units: Dictionary = {}      # id -> 敌人/衍生物模板
var chapter: Dictionary = {}
var validation_errors: Array = []
var loaded := false


func _ready() -> void:
	load_all()


func load_all() -> bool:
	validation_errors = []
	gods = {}
	god_order = []
	cards = {}
	card_order = []
	relics = {}
	relic_order = []
	units = {}
	chapter = {}
	loaded = false

	var b = _read_json("balance.json")
	var g = _read_json("gods.json")
	var c = _read_json("cards.json")
	var r = _read_json("relics.json")
	var e = _read_json("enemies.json")
	var ch = _read_json("chapter1.json")
	if b == null or g == null or c == null or r == null or e == null or ch == null:
		validation_errors.append("核心数据文件缺失或 JSON 解析失败")
		return false

	balance = b
	chapter = ch
	for god in g.get("gods", []):
		gods[god.id] = god
		god_order.append(god.id)
	for card in c.get("cards", []):
		cards[card.id] = card
		card_order.append(card.id)
	for relic in r.get("relics", []):
		relics[relic.id] = relic
		relic_order.append(relic.id)
	for enemy_id in e.get("enemies", {}):
		var tpl: Dictionary = e.enemies[enemy_id].duplicate(true)
		tpl["id"] = enemy_id
		units[enemy_id] = tpl
	for token_id in e.get("tokens", {}):
		var tpl2: Dictionary = e.tokens[token_id].duplicate(true)
		tpl2["id"] = token_id
		units[token_id] = tpl2

	_validate()
	loaded = validation_errors.is_empty()
	return loaded


func _read_json(filename: String) -> Variant:
	var path := DATA_DIR + filename
	if not FileAccess.file_exists(path):
		validation_errors.append("找不到数据文件：%s" % path)
		return null
	var text := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	if parsed == null:
		validation_errors.append("JSON 解析失败：%s" % path)
		return null
	return parsed


# ============================================================
# 数据校验
# ============================================================

func _validate() -> void:
	# 全局数值
	for key in ["tick_seconds", "energy", "hand", "lane_capacity", "awakening", "heal_interval_ticks", "overtime", "rest", "shop"]:
		if not balance.has(key):
			_err("balance.json 缺少字段 %s" % key)

	# 卡牌
	for card_id in card_order:
		var card: Dictionary = cards[card_id]
		for key in ["id", "god", "name", "emblem", "type", "rarity", "cost", "desc"]:
			if not card.has(key):
				_err("卡牌 %s 缺少字段 %s" % [card_id, key])
		if card.get("god", "") != "" and not gods.has(card.god):
			_err("卡牌 %s 的主神 %s 不存在" % [card_id, card.god])
		if not RARITIES.has(card.get("rarity", "")):
			_err("卡牌 %s 稀有度非法：%s" % [card_id, card.get("rarity", "")])
		if int(card.get("cost", -1)) < 0:
			_err("卡牌 %s 费用非法" % card_id)
		if card.get("type", "") == "unit":
			if not card.has("unit"):
				_err("单位卡 %s 缺少 unit 字段" % card_id)
			else:
				_validate_unit_tpl("卡牌 %s" % card_id, card.unit)
		elif card.get("type", "") == "spell":
			if not card.has("effects") or card.effects.is_empty():
				_err("法术卡 %s 缺少 effects" % card_id)
			else:
				_validate_effects("卡牌 %s" % card_id, card.effects, BATTLE_EFFECTS)
		else:
			_err("卡牌 %s 类型非法：%s" % [card_id, card.get("type", "")])

	# 主神
	for god_id in god_order:
		var god: Dictionary = gods[god_id]
		for key in ["id", "name", "title", "emblem", "hp", "desc", "awakening", "starter_deck", "card_pool"]:
			if not god.has(key):
				_err("主神 %s 缺少字段 %s" % [god_id, key])
		if god.has("awakening"):
			if not god.awakening.has("effects"):
				_err("主神 %s 觉醒缺少 effects" % god_id)
			else:
				_validate_effects("主神 %s 觉醒" % god_id, god.awakening.effects, BATTLE_EFFECTS)
		for cid in god.get("starter_deck", []):
			if not cards.has(cid):
				_err("主神 %s 初始牌组引用了不存在的卡牌 %s" % [god_id, cid])
		for cid in god.get("card_pool", []):
			if not cards.has(cid):
				_err("主神 %s 卡池引用了不存在的卡牌 %s" % [god_id, cid])
			elif cards[cid].god != god_id:
				_err("主神 %s 卡池中的 %s 属于其他主神" % [god_id, cid])
		if god.get("starter_deck", []).size() != 8:
			_err("主神 %s 初始牌组应为 8 张" % god_id)

	# 衍生物与敌人
	for unit_id in units:
		_validate_unit_tpl("单位 %s" % unit_id, units[unit_id])

	# 遗物
	for relic_id in relic_order:
		var relic: Dictionary = relics[relic_id]
		for key in ["id", "name", "emblem", "rarity", "desc", "hooks"]:
			if not relic.has(key):
				_err("遗物 %s 缺少字段 %s" % [relic_id, key])
		for hook in relic.get("hooks", []):
			if not RELIC_HOOKS.has(hook.get("type", "")):
				_err("遗物 %s 使用了未知钩子 %s" % [relic_id, hook.get("type", "")])

	# 遭遇战
	for enc_id in chapter.get("encounters", {}):
		var enc: Dictionary = chapter.encounters[enc_id]
		for key in ["name", "core_name", "core_hp", "waves"]:
			if not enc.has(key):
				_err("遭遇战 %s 缺少字段 %s" % [enc_id, key])
		if int(enc.get("core_hp", 0)) <= 0:
			_err("遭遇战 %s 核心生命非法" % enc_id)
		for wave in enc.get("waves", []):
			for sp in wave.get("spawns", []):
				if not units.has(sp.get("enemy", "")):
					_err("遭遇战 %s 引用了不存在的敌人 %s" % [enc_id, sp.get("enemy", "")])
				if int(sp.get("lane", -1)) < 0 or int(sp.get("lane", -1)) > 2:
					_err("遭遇战 %s 波次战线非法" % enc_id)
		if enc.has("boss"):
			var boss: Dictionary = enc.boss
			if not units.has(boss.get("enemy", "")):
				_err("遭遇战 %s Boss 引用了不存在的敌人" % enc_id)
			if not boss.has("phases") or boss.phases.is_empty():
				_err("遭遇战 %s Boss 缺少阶段配置" % enc_id)
			for ph in boss.get("phases", []):
				if not units.has(ph.get("summon_enemy", "")):
					_err("遭遇战 %s Boss 阶段引用了不存在的召唤物" % enc_id)

	# 地图层
	var layers: Array = chapter.get("layers", [])
	if layers.size() != 8:
		_err("章节地图应为 8 层，当前 %d 层" % layers.size())
	for layer_idx in range(layers.size()):
		var layer: Array = layers[layer_idx]
		if layer.is_empty():
			_err("地图第 %d 层为空" % (layer_idx + 1))
		for node in layer:
			if not NODE_TYPES.has(node.get("type", "")):
				_err("地图第 %d 层节点类型非法：%s" % [layer_idx + 1, node.get("type", "")])
			if node.get("type", "") in ["battle", "elite", "boss"]:
				if not chapter.get("encounters", {}).has(node.get("encounter", "")):
					_err("地图第 %d 层引用了不存在的遭遇战 %s" % [layer_idx + 1, node.get("encounter", "")])
	if not layers.is_empty() and layers[-1].size() != 1:
		_err("地图最后一层应为单个 Boss 节点")
	if not layers.is_empty() and layers[-1][0].get("type", "") != "boss":
		_err("地图最后一层必须为 Boss 节点")

	# 事件
	if chapter.get("events", {}).is_empty():
		_err("章节没有配置事件")
	for ev_id in chapter.get("events", {}):
		var ev: Dictionary = chapter.events[ev_id]
		for key in ["name", "emblem", "text", "options"]:
			if not ev.has(key):
				_err("事件 %s 缺少字段 %s" % [ev_id, key])
		if ev.get("options", []).is_empty():
			_err("事件 %s 没有选项" % ev_id)
		for opt in ev.get("options", []):
			for eff in opt.get("effects", []):
				if not EVENT_EFFECTS.has(eff.get("type", "")):
					_err("事件 %s 使用了未知效果类型 %s" % [ev_id, eff.get("type", "")])
				if eff.get("type", "") == "random_card" and not god_has_any_card():
					_err("没有可用卡牌")


func _err(msg: String) -> void:
	if not validation_errors.has(msg):
		validation_errors.append(msg)


func god_has_any_card() -> bool:
	return not card_order.is_empty()


func _validate_unit_tpl(label: String, tpl: Dictionary) -> void:
	for key in ["hp", "atk", "attack_interval"]:
		if not tpl.has(key) or int(tpl.get(key, 0)) <= 0:
			_err("%s 缺少合法字段 %s" % [label, key])
	for kw in tpl.get("keywords", []):
		if not VALID_KEYWORDS.has(kw):
			_err("%s 使用了未知关键词 %s" % [label, kw])
	if not tpl.get("on_deploy", []).is_empty():
		_validate_effects(label + " 登场效果", tpl.on_deploy, BATTLE_EFFECTS)
	if not tpl.get("on_death", []).is_empty():
		_validate_effects(label + " 亡语", tpl.on_death, BATTLE_EFFECTS)


func _validate_effects(label: String, effects: Array, allowed: Array) -> void:
	for eff in effects:
		var t: String = str(eff.get("type", ""))
		if not allowed.has(t):
			_err("%s 使用了未知效果 %s" % [label, t])
		if t == "summon" and not units.has(eff.get("unit_id", "")):
			_err("%s 召唤了不存在的单位 %s" % [label, eff.get("unit_id", "")])
		if t in ["damage_front", "damage_all_enemies", "heal_lane_allies", "shield_lane_allies", "buff_lane_atk", "heal_god", "draw", "gain_energy"]:
			if not eff.has("amount") and not eff.has("count"):
				_err("%s 效果 %s 缺少数值" % [label, t])


# ============================================================
# 查询接口
# ============================================================

func get_battle_data() -> Dictionary:
	return {
		"balance": balance,
		"cards": cards,
		"units": units,
		"relics": relics,
		"gods": gods,
		"chapter": chapter,
	}


func get_god(god_id: String) -> Dictionary:
	return gods.get(god_id, {})


func get_god_cards(god_id: String) -> Array:
	var out: Array = []
	for cid in card_order:
		if cards[cid].god == god_id:
			out.append(cards[cid])
	return out


func get_relic(relic_id: String) -> Dictionary:
	return relics.get(relic_id, {})


func get_card(card_id: String) -> Dictionary:
	return cards.get(card_id, {})


func get_unit(unit_id: String) -> Dictionary:
	return units.get(unit_id, {})


func get_relic_hook_sum(relic_ids: Array, hook_type: String) -> float:
	var total := 0.0
	for rid in relic_ids:
		var relic: Dictionary = relics.get(rid, {})
		for hook in relic.get("hooks", []):
			if hook.get("type", "") == hook_type:
				total += float(hook.get("value", 0.0))
	return total
