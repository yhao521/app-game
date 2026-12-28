class_name UnitState
extends RefCounted
## 战场上单个单位的运行时状态（纯数据，不依赖场景树）。

var uid := 0
var template_id := ""
var name := ""
var short_name := ""
var emblem := ""
var side := 0            # 0 = 玩家，1 = 敌方
var lane := 0
var hp := 1
var max_hp := 1
var atk := 1
var attack_interval := 4
var timer := 0
var shield := 0
var keywords: Array = []
var heal_power := 0
var heal_interval := 4     # 治疗间隔（拍），默认取 balance.heal_interval_ticks，可按单位模板覆盖
var heal_timer := 0
var on_deploy: Array = []
var on_death: Array = []
var alive := true
var splash_buff := 0      # 宙斯觉醒：剩余附带溅射的攻击次数
var is_summon := false
var source_card_id := ""


func has_kw(kw: String) -> bool:
	return keywords.has(kw)


func to_brief() -> Dictionary:
	return {
		"uid": uid, "name": name, "short_name": short_name, "emblem": emblem,
		"side": side, "lane": lane, "hp": hp, "max_hp": max_hp, "atk": atk,
		"shield": shield, "keywords": keywords.duplicate(),
	}
