extends Node
## 试炼流程管理：地图推进、节点选择、战斗结算、奖励、商店、事件、休整与存档衔接。

signal run_updated

const RARITY_WEIGHTS := {"common": 6.0, "rare": 3.0, "epic": 1.5}

var run: RunState = null
var last_result: Dictionary = {}


# ============================================================
# 基础存取
# ============================================================

func new_run(god_id: String, custom_seed: int = -1) -> bool:
	var god: Dictionary = GameData.get_god(god_id)
	if god.is_empty():
		return false
	var s := custom_seed
	if s < 0:
		s = int(Time.get_unix_time_from_system() * 1000.0) % 2147483647
	if s <= 0:
		s = 1
	var layers := MapGenerator.generate(GameData.chapter, s)
	run = RunState.create(god, s, layers)
	save()
	return true


func save() -> void:
	if run != null:
		SaveManager.save_run(run.to_dict())
	run_updated.emit()
	if has_node("/root/EventBus"):
		EventBus.run_updated.emit()


func try_load_run() -> bool:
	if run != null:
		return true
	if not SaveManager.has_run():
		return false
	var r := RunState.from_dict(SaveManager.load_run())
	if r.god_id == "" or GameData.get_god(r.god_id).is_empty() or r.map_layers.is_empty():
		SaveManager.clear_run()
		return false
	run = r
	return true


func has_run() -> bool:
	return run != null


func resolve_entry_scene() -> String:
	if run == null:
		return "main_menu"
	if not run.pending_reward.is_empty():
		return "reward"
	if not run.pending_node.is_empty():
		return node_scene(str(run.pending_node.get("type", "")))
	return "map"


func node_scene(node_type: String) -> String:
	match node_type:
		"battle", "elite", "boss":
			return "battle"
		"event":
			return "event"
		"shop":
			return "shop"
		"rest":
			return "rest"
	return "map"


# ============================================================
# 工具
# ============================================================

func _derive_seed(salt: String, extra: int = 0) -> int:
	var base := 1 if run == null else int(run.seed)
	var layer := 0 if run == null else run.layer_index
	var h: int = base * 1000003 + salt.hash() + extra * 7919 + layer * 131 + 17
	if h < 0:
		h = -h
	return (h % 2147483646) + 1


func _make_rng(salt: String, extra: int = 0) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = _derive_seed(salt, extra)
	return rng


func _hook_sum(hook_type: String) -> float:
	if run == null:
		return 0.0
	return GameData.get_relic_hook_sum(run.relics, hook_type)


func _weighted_pick(rng: RandomNumberGenerator, ids: Array) -> String:
	if ids.is_empty():
		return ""
	var total := 0.0
	var weights: Array = []
	for cid in ids:
		var rarity := str(GameData.cards[cid].get("rarity", "common"))
		var w := float(RARITY_WEIGHTS.get(rarity, 1.0))
		weights.append(w)
		total += w
	var roll := rng.randf() * total
	var acc := 0.0
	for i in range(ids.size()):
		acc += float(weights[i])
		if roll <= acc:
			return ids[i]
	return ids[-1]


func _roll_card(rng: RandomNumberGenerator) -> String:
	if run == null:
		return ""
	var pool: Array = GameData.get_god(run.god_id).get("card_pool", [])
	return _weighted_pick(rng, pool.duplicate())


func _roll_unowned_relic(rng: RandomNumberGenerator, exclude: Array = []) -> String:
	var candidates: Array = []
	for rid in GameData.relic_order:
		if not run.relics.has(rid) and not exclude.has(rid):
			candidates.append(rid)
	if candidates.is_empty():
		return ""
	return candidates[rng.randi_range(0, candidates.size() - 1)]


func _card_price(card_id: String) -> int:
	var card: Dictionary = GameData.cards.get(card_id, {})
	var prices: Dictionary = GameData.balance.shop.prices
	match str(card.get("rarity", "common")):
		"rare": return int(prices.card_rare)
		"epic": return int(prices.card_epic)
	return int(prices.card_common)


func _discounted(value: int, discount: float) -> int:
	return max(1, int(round(float(value) * (1.0 - discount))))


# ============================================================
# 地图与节点选择
# ============================================================

func current_layer_nodes() -> Array:
	if run == null:
		return []
	if run.layer_index < 0 or run.layer_index >= run.map_layers.size():
		return []
	return run.map_layers[run.layer_index]


func select_node(node_id: String) -> bool:
	if run == null or not run.pending_node.is_empty():
		return false
	var chosen: Dictionary = {}
	for n in current_layer_nodes():
		if str(n.get("id", "")) == node_id:
			chosen = n.duplicate(true)
			break
	if chosen.is_empty():
		return false
	var ntype: String = str(chosen.get("type", ""))
	if ntype == "event" and not chosen.has("event_id"):
		chosen["event_id"] = _pick_event()
	elif ntype == "shop" and not chosen.has("shop"):
		chosen["shop"] = _generate_shop_state()
	run.pending_node = chosen
	save()
	return true


func _pick_event() -> String:
	var all_ids: Array = GameData.chapter.get("events", {}).keys()
	all_ids.sort()
	if all_ids.is_empty():
		return ""
	var fresh: Array = []
	for ev_id in all_ids:
		if not run.visited_events.has(ev_id):
			fresh.append(ev_id)
	var pool: Array = fresh if not fresh.is_empty() else all_ids
	var rng := _make_rng("event_pick", run.visited_events.size())
	var ev_id: String = pool[rng.randi_range(0, pool.size() - 1)]
	run.visited_events.append(ev_id)
	return ev_id


# ============================================================
# 战斗
# ============================================================

func build_battle_config() -> Dictionary:
	if run == null:
		return {}
	var node: Dictionary = run.pending_node
	return {
		"god_id": run.god_id,
		"god_hp": run.hp,
		"god_max_hp": run.max_hp,
		"deck": run.deck.duplicate(),
		"relics": run.relics.duplicate(),
		"seed": _derive_seed("battle"),
		"encounter_id": str(node.get("encounter", "")),
	}


func resolve_battle(victory: bool, result: Dictionary = {}) -> void:
	if run == null:
		return
	var node: Dictionary = run.pending_node
	var node_type: String = str(node.get("type", "battle"))
	var chapter: Dictionary = GameData.chapter
	var rewards: Dictionary = chapter.get("rewards", {})

	if not victory:
		var reached := clampi(run.layer_index + 1, 1, 8)
		last_result = {
			"victory": false, "god_id": run.god_id, "layer_reached": reached,
			"max_layer": 8, "gold": run.gold, "deck_size": run.deck.size(),
			"relics": run.relics.duplicate(), "stats": run.stats.duplicate(),
			"reason": "主神倒下了",
		}
		SaveManager.record_run(false, run.god_id, reached)
		run = null
		if has_node("/root/EventBus"):
			EventBus.run_updated.emit()
		return

	# 胜利结算
	run.hp = clampi(int(result.get("god_hp", run.hp)), 1, run.max_hp)
	var gold_range: Array = rewards.get("battle_gold", [15, 25])
	if node_type == "elite":
		gold_range = rewards.get("elite_gold", [30, 40])
	elif node_type == "boss":
		gold_range = [0, 0]
	var rng := _make_rng("gold")
	var gold_gain := rng.randi_range(int(gold_range[0]), int(gold_range[1]))
	gold_gain += int(_hook_sum("battle_gold_bonus"))
	run.gold += gold_gain
	run.stats["gold_earned"] = int(run.stats.get("gold_earned", 0)) + gold_gain
	run.stats["battles_won"] = int(run.stats.get("battles_won", 0)) + 1
	if node_type == "elite":
		run.stats["elite_won"] = int(run.stats.get("elite_won", 0)) + 1
	run.stats["nodes_visited"] = int(run.stats.get("nodes_visited", 0)) + 1
	run.stats["turns"] = int(run.stats.get("turns", 0)) + int(result.get("ticks", 0))
	run.stats["damage_dealt"] = int(run.stats.get("damage_dealt", 0)) + int(result.get("damage_dealt", 0))

	# 推进层数并生成奖励
	run.layer_index += 1
	_apply_node_heal()
	var encounter: Dictionary = chapter.encounters.get(str(node.get("encounter", "")), {})
	var pr: Dictionary = {
		"final": node_type == "boss",
		"gold_gain": gold_gain,
		"card_choices": [],
		"relic_choices": [],
		"title": str(node.get("title", encounter.get("name", ""))),
		"node_type": node_type,
		"skip_gold": int(rewards.get("skip_card_gold", 10)),
	}
	if node_type != "boss":
		pr.card_choices = _roll_card_choices(int(rewards.get("card_choices", 3)))
		if node_type == "elite":
			pr.relic_choices = _roll_relic_choices(int(rewards.get("relic_choices", 3)))
	run.pending_node = {}
	run.pending_reward = pr
	save()


func _apply_node_heal() -> void:
	var heal := int(_hook_sum("node_heal"))
	if heal > 0 and run != null:
		run.hp = mini(run.max_hp, run.hp + heal)


func _roll_card_choices(count: int) -> Array:
	var pool: Array = GameData.get_god(run.god_id).get("card_pool", []).duplicate()
	var rng := _make_rng("reward_card")
	var out: Array = []
	while out.size() < count and not pool.is_empty():
		var pick := _weighted_pick(rng, pool)
		out.append(pick)
		pool.erase(pick)
	return out


func _roll_relic_choices(count: int) -> Array:
	var candidates: Array = []
	for rid in GameData.relic_order:
		if not run.relics.has(rid):
			candidates.append(rid)
	var rng := _make_rng("reward_relic")
	# Fisher-Yates 洗牌
	for i in range(candidates.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp = candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp
	return candidates.slice(0, min(count, candidates.size()))


# ============================================================
# 奖励领取
# ============================================================

func choose_reward_card(card_id: String) -> bool:
	if run == null or run.pending_reward.is_empty():
		return false
	var pr: Dictionary = run.pending_reward
	var choices: Array = pr.get("card_choices", [])
	if choices.is_empty():
		return false
	if card_id == "":
		run.gold += int(pr.get("skip_gold", 10))
		run.stats["gold_earned"] = int(run.stats.get("gold_earned", 0)) + int(pr.get("skip_gold", 10))
		pr["skipped_card"] = true
	elif choices.has(card_id):
		run.deck.append(card_id)
		pr["picked_card"] = card_id
	else:
		return false
	pr.card_choices = []
	run.pending_reward = pr
	save()
	return true


func choose_reward_relic(relic_id: String) -> bool:
	if run == null or run.pending_reward.is_empty():
		return false
	var pr: Dictionary = run.pending_reward
	var choices: Array = pr.get("relic_choices", [])
	if choices.is_empty():
		return false
	if relic_id != "":
		if not choices.has(relic_id):
			return false
		run.relics.append(relic_id)
		pr["picked_relic"] = relic_id
	else:
		pr["skipped_relic"] = true
	pr.relic_choices = []
	run.pending_reward = pr
	save()
	return true


func reward_done() -> bool:
	if run == null or run.pending_reward.is_empty():
		return true
	return run.pending_reward.get("card_choices", []).is_empty() and run.pending_reward.get("relic_choices", []).is_empty()


func claim_reward() -> String:
	if run == null:
		return "main_menu"
	var pr: Dictionary = run.pending_reward
	if bool(pr.get("final", false)):
		finish_run(true)
		return "result"
	run.pending_reward = {}
	save()
	return "map"


func finish_run(victory: bool) -> void:
	if run == null:
		return
	var reached := clampi(run.layer_index, 1, 8)
	last_result = {
		"victory": victory, "god_id": run.god_id, "layer_reached": reached,
		"max_layer": 8, "gold": run.gold, "deck_size": run.deck.size(),
		"relics": run.relics.duplicate(), "stats": run.stats.duplicate(),
		"reason": "击败混沌魔像，通关第一章！" if victory else "试炼中止",
	}
	SaveManager.record_run(victory, run.god_id, reached)
	run = null
	last_result["victory"] = victory
	if has_node("/root/EventBus"):
		EventBus.run_updated.emit()


# ============================================================
# 事件
# ============================================================

func apply_event_option(opt_index: int) -> Dictionary:
	if run == null or run.pending_node.is_empty():
		return {"ok": false, "message": "没有可处理的事件"}
	var node: Dictionary = run.pending_node
	var ev: Dictionary = GameData.chapter.events.get(str(node.get("event_id", "")), {})
	var options: Array = ev.get("options", [])
	if opt_index < 0 or opt_index >= options.size():
		return {"ok": false, "message": "无效选项"}
	var opt: Dictionary = options[opt_index]
	var req := int(opt.get("requires_gold", 0))
	if run.gold < req:
		return {"ok": false, "message": "金币不足（需要 %d）" % req}
	var ctx := {"name": "", "emblem": "", "custom_text": ""}
	for eff in opt.get("effects", []):
		_apply_event_effect(eff, ctx)
	var text := str(opt.get("result", ""))
	if text == "":
		text = str(ctx.get("custom_text", "命运已定。"))
	text = text.replace("{name}", str(ctx.get("name", "")))
	node["event_result"] = {
		"text": text, "event_name": str(ev.get("name", "")),
		"emblem": str(ctx.get("emblem", ev.get("emblem", ""))),
		"chosen": str(opt.get("text", "")),
	}
	run.pending_node = node
	save()
	return {"ok": true, "message": text}


func _apply_event_effect(eff: Dictionary, ctx: Dictionary) -> void:
	var type := str(eff.get("type", ""))
	var value := int(eff.get("value", 0))
	match type:
		"heal":
			var healed: int = mini(value, run.max_hp - run.hp)
			run.hp += max(0, healed)
		"damage":
			run.hp = maxi(1, run.hp - value)
		"gold":
			run.gold = maxi(0, run.gold + value)
		"random_relic":
			var rng := _make_rng("random_relic", run.visited_events.size() + run.relics.size())
			var rid := _roll_unowned_relic(rng)
			if rid == "":
				run.gold += 25
				ctx.name = "25 金币"
				ctx.emblem = "金"
			else:
				run.relics.append(rid)
				ctx.name = str(GameData.relics[rid].name)
				ctx.emblem = str(GameData.relics[rid].emblem)
		"random_card":
			var rng2 := _make_rng("random_card", run.visited_events.size() + run.deck.size())
			var cid := _roll_card(rng2)
			if cid != "":
				run.deck.append(cid)
				ctx.name = str(GameData.cards[cid].name)
				ctx.emblem = str(GameData.cards[cid].emblem)
		"gamble":
			var cost := int(eff.get("cost", 0))
			var win := int(eff.get("win", 0))
			run.gold = maxi(0, run.gold - cost)
			var rng3 := _make_rng("gamble", run.deck.size() + run.gold)
			if rng3.randf() < 0.5:
				run.gold += win
				run.stats["gold_earned"] = int(run.stats.get("gold_earned", 0)) + win
				ctx.custom_text = "骰子叮当作响——你赢了！获得 %d 金币。" % win
			else:
				ctx.custom_text = "骰子停下——唉，你输掉了 %d 金币。" % cost


func finish_nonbattle_node() -> void:
	if run == null:
		return
	run.layer_index += 1
	run.pending_node = {}
	run.stats["nodes_visited"] = int(run.stats.get("nodes_visited", 0)) + 1
	_apply_node_heal()
	save()


# ============================================================
# 商店
# ============================================================

func _generate_shop_state() -> Dictionary:
	var rng := _make_rng("shop")
	var shop_cfg: Dictionary = GameData.chapter.get("shops", {}).get("default", {"card_slots": 2, "relic_slots": 1})
	var discount: float = clampf(_hook_sum("shop_discount"), 0.0, 0.9)
	var prices: Dictionary = GameData.balance.shop.prices
	var items: Array = []
	for _i in range(int(shop_cfg.get("card_slots", 2))):
		var cid := _roll_card(rng)
		if cid == "":
			continue
		items.append({"kind": "card", "card_id": cid, "price": _discounted(_card_price(cid), discount), "sold": false})
	for _i in range(int(shop_cfg.get("relic_slots", 1))):
		var exclude: Array = []
		for it in items:
			if it.kind == "relic":
				exclude.append(it.relic_id)
		var rid := _roll_unowned_relic(rng, exclude)
		if rid != "":
			items.append({"kind": "relic", "relic_id": rid, "price": _discounted(int(prices.relic), discount), "sold": false})
	items.append({"kind": "heal", "price": _discounted(int(prices.heal), discount), "sold": false, "percent": float(GameData.balance.shop.heal_percent)})
	items.append({"kind": "remove", "price": _discounted(int(prices.remove), discount), "sold": false})
	return {"items": items, "free_refresh_left": int(_hook_sum("shop_free_refresh")), "refresh_count": 0}


func shop_state() -> Dictionary:
	if run == null:
		return {}
	return run.pending_node.get("shop", {})


func shop_buy(index: int) -> Dictionary:
	if run == null:
		return {"ok": false, "message": "没有进行中的试炼"}
	var shop: Dictionary = run.pending_node.get("shop", {})
	var items: Array = shop.get("items", [])
	if index < 0 or index >= items.size():
		return {"ok": false, "message": "无效商品"}
	var item: Dictionary = items[index]
	if bool(item.get("sold", false)):
		return {"ok": false, "message": "该商品已售出"}
	var price := int(item.get("price", 0))
	if item.kind == "remove":
		return {"ok": false, "message": "请选择要移除的卡牌", "needs_remove": true}
	if item.kind == "heal" and run.hp >= run.max_hp:
		return {"ok": false, "message": "主神生命已满"}
	if run.gold < price:
		return {"ok": false, "message": "金币不足"}
	var message := ""
	match str(item.kind):
		"card":
			run.gold -= price
			run.deck.append(str(item.card_id))
			item["sold"] = true
			message = "购入了「%s」" % GameData.cards[item.card_id].name
		"relic":
			run.gold -= price
			run.relics.append(str(item.relic_id))
			item["sold"] = true
			message = "购入了遗物「%s」" % GameData.relics[item.relic_id].name
		"heal":
			run.gold -= price
			var healed: int = mini(run.max_hp - run.hp, int(ceil(run.max_hp * float(item.get("percent", 0.25)))))
			run.hp += healed
			item["sold"] = true
			message = "恢复了 %d 点生命" % healed
		_:
			return {"ok": false, "message": "未知商品类型"}
	items[index] = item
	shop["items"] = items
	run.pending_node["shop"] = shop
	save()
	return {"ok": true, "message": message}


func shop_remove_card(deck_index: int) -> Dictionary:
	if run == null:
		return {"ok": false, "message": "没有进行中的试炼"}
	var shop: Dictionary = run.pending_node.get("shop", {})
	var items: Array = shop.get("items", [])
	var remove_idx := -1
	for i in range(items.size()):
		if items[i].kind == "remove" and not bool(items[i].get("sold", false)):
			remove_idx = i
			break
	if remove_idx < 0:
		return {"ok": false, "message": "没有可用的移除服务"}
	if deck_index < 0 or deck_index >= run.deck.size():
		return {"ok": false, "message": "无效的卡牌"}
	var price := int(items[remove_idx].price)
	if run.gold < price:
		return {"ok": false, "message": "金币不足"}
	var removed_id := str(run.deck[deck_index])
	run.gold -= price
	run.deck.remove_at(deck_index)
	items[remove_idx]["sold"] = true
	shop["items"] = items
	run.pending_node["shop"] = shop
	save()
	return {"ok": true, "message": "移除了「%s」" % GameData.cards[removed_id].name}


func shop_refresh() -> Dictionary:
	if run == null:
		return {"ok": false, "message": "没有进行中的试炼"}
	var shop: Dictionary = run.pending_node.get("shop", {})
	var cost := 0
	var free_left := int(shop.get("free_refresh_left", 0))
	if free_left > 0:
		shop["free_refresh_left"] = free_left - 1
	else:
		cost = int(GameData.balance.shop.refresh_cost)
		if run.gold < cost:
			return {"ok": false, "message": "金币不足（刷新需要 %d 金币）" % cost}
		run.gold -= cost
	var count := int(shop.get("refresh_count", 0)) + 1
	shop["refresh_count"] = count
	var discount: float = clampf(_hook_sum("shop_discount"), 0.0, 0.9)
	var rng := _make_rng("shop_refresh", count)
	var items: Array = shop.get("items", [])
	for it in items:
		if bool(it.get("sold", false)):
			continue
		if it.kind == "card":
			var cid := _roll_card(rng)
			if cid != "":
				it["card_id"] = cid
				it["price"] = _discounted(_card_price(cid), discount)
		elif it.kind == "relic":
			var exclude: Array = []
			for other in items:
				if other.kind == "relic" and other != it:
					exclude.append(other.relic_id)
			var rid := _roll_unowned_relic(rng, exclude)
			if rid != "":
				it["relic_id"] = rid
			it["price"] = _discounted(int(GameData.balance.shop.prices.relic), discount)
	shop["items"] = items
	run.pending_node["shop"] = shop
	save()
	return {"ok": true, "message": "免费刷新！" if cost == 0 else "花费 %d 金币刷新了商品" % cost}


func shop_leave() -> void:
	if run == null:
		return
	finish_nonbattle_node()


# ============================================================
# 休整
# ============================================================

func rest_choose(kind: String) -> void:
	if run == null:
		return
	if kind == "heal":
		var pct := float(GameData.balance.rest.heal_percent)
		var healed: int = mini(run.max_hp - run.hp, int(ceil(run.max_hp * pct)))
		run.hp += max(0, healed)
	else:
		var gold := int(GameData.balance.rest.gold)
		run.gold += gold
		run.stats["gold_earned"] = int(run.stats.get("gold_earned", 0)) + gold
	finish_nonbattle_node()
