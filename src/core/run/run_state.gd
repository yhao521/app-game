class_name RunState
extends RefCounted
## 单局试炼的完整状态，可序列化为存档。

var seed := 1
var god_id := ""
var hp := 100
var max_hp := 100
var gold := 25
var deck: Array = []
var relics: Array = []
var layer_index := 0                 # 下一层要挑战的层索引（0 起）
var map_layers: Array = []           # 每层的候选节点
var pending_node: Dictionary = {}    # 已进入但尚未完成的节点
var pending_reward: Dictionary = {}  # 已胜利、等待领取的奖励
var visited_events: Array = []
var completed := false
var stats: Dictionary = {
	"battles_won": 0, "elite_won": 0, "gold_earned": 0,
	"nodes_visited": 0, "turns": 0, "damage_dealt": 0,
}


static func create(god: Dictionary, run_seed: int, map_layers: Array) -> RunState:
	var r := RunState.new()
	r.seed = run_seed
	r.god_id = god.id
	r.hp = int(god.hp)
	r.max_hp = int(god.hp)
	r.gold = 25
	r.deck = god.starter_deck.duplicate()
	r.relics = []
	r.layer_index = 0
	r.map_layers = map_layers
	r.pending_node = {}
	r.pending_reward = {}
	r.visited_events = []
	r.completed = false
	return r


func to_dict() -> Dictionary:
	return {
		"seed": seed,
		"god_id": god_id,
		"hp": hp,
		"max_hp": max_hp,
		"gold": gold,
		"deck": deck.duplicate(),
		"relics": relics.duplicate(),
		"layer_index": layer_index,
		"map_layers": map_layers.duplicate(true),
		"pending_node": pending_node.duplicate(true),
		"pending_reward": pending_reward.duplicate(true),
		"visited_events": visited_events.duplicate(),
		"completed": completed,
		"stats": stats.duplicate(true),
	}


static func from_dict(d: Dictionary) -> RunState:
	var r := RunState.new()
	r.seed = int(d.get("seed", 1))
	r.god_id = str(d.get("god_id", ""))
	r.hp = int(d.get("hp", 1))
	r.max_hp = int(d.get("max_hp", 100))
	r.gold = int(d.get("gold", 0))
	r.deck = _to_string_array(d.get("deck", []))
	r.relics = _to_string_array(d.get("relics", []))
	r.layer_index = int(d.get("layer_index", 0))
	r.map_layers = d.get("map_layers", []).duplicate(true)
	r.pending_node = d.get("pending_node", {}).duplicate(true)
	r.pending_reward = d.get("pending_reward", {}).duplicate(true)
	r.visited_events = _to_string_array(d.get("visited_events", []))
	r.completed = bool(d.get("completed", false))
	var s: Dictionary = d.get("stats", {})
	r.stats = {}
	for key in ["battles_won", "elite_won", "gold_earned", "nodes_visited", "turns", "damage_dealt"]:
		r.stats[key] = int(s.get(key, 0))
	return r


static func _to_string_array(value) -> Array:
	var out: Array = []
	if value is Array:
		for v in value:
			out.append(str(v))
	return out


func get_god_def() -> Dictionary:
	return GameData.get_god(god_id)


func total_cards() -> int:
	return deck.size()


func is_dead() -> bool:
	return hp <= 0
