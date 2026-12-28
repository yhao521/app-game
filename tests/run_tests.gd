extends Node
## 无头自动化测试入口：
##   godot --headless --path . res://tests/test_runner.tscn
## 覆盖：数据校验、存档、战斗核心逻辑、Boss/超时、整局流程冒烟。

const TEST_SAVE := "user://test_save.json"

var total_passed := 0
var total_failed := 0
var _passed := 0
var _failed := 0
var _test_name := ""


func _ready() -> void:
	SaveManager._path_override = TEST_SAVE
	_cleanup_test_files()
	SaveManager.load_save()
	RunManager.run = null
	RunManager.last_result = {}

	_run("数据校验", test_data_validation)
	_run("存档与版本化", test_save_roundtrip)
	_run("出牌规则", test_play_card_rules)
	_run("战斗基础与关键词", test_combat_mechanics)
	_run("主神觉醒", test_awakening)
	_run("遗物钩子", test_relics)
	_run("Boss 阶段与超时", test_boss_and_overtime)
	_run("胜负判定", test_win_lose)
	_run("同种子确定性", test_determinism)
	_run("返回键路由与生命周期", test_back_navigation_lifecycle)
	_run("整局流程冒烟（宙斯）", test_full_run_zeus)
	_run("整局流程冒烟（女娲）", test_full_run_nuwa)

	_cleanup_test_files()
	print("")
	print("========================================")
	print("测试完成：通过 %d，失败 %d" % [total_passed, total_failed])
	print("========================================")
	get_tree().quit(1 if total_failed > 0 else 0)


func _run(test_name: String, fn: Callable) -> void:
	_test_name = test_name
	_passed = 0
	_failed = 0
	print("\n--- %s ---" % test_name)
	fn.call()
	total_passed += _passed
	total_failed += _failed
	print("  => %s（通过 %d，失败 %d）" % ["PASS" if _failed == 0 else "FAIL", _passed, _failed])


func _check(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		var line := "  [FAIL] %s: %s" % [_test_name, msg]
		print(line)


func _eq(actual, expected, msg: String) -> void:
	_check(actual == expected, "%s（实际 %s，期望 %s）" % [msg, str(actual), str(expected)])


func _cleanup_test_files() -> void:
	for p in [TEST_SAVE, TEST_SAVE + ".bak", TEST_SAVE + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


# ============================================================
# 辅助
# ============================================================

func _new_sim(god_id: String, encounter_id: String, seed_num: int, opts: Dictionary = {}) -> BattleSim:
	var god: Dictionary = GameData.get_god(god_id)
	var cfg := {
		"god_id": god_id,
		"god_hp": int(opts.get("god_hp", god.hp)),
		"god_max_hp": int(god.hp),
		"deck": opts.get("deck", god.starter_deck.duplicate()),
		"relics": opts.get("relics", []),
		"seed": seed_num,
		"encounter_id": encounter_id,
	}
	var sim := BattleSim.new()
	sim.setup(GameData.get_battle_data(), cfg)
	return sim


func _card_tpl(card_id: String) -> Dictionary:
	var card: Dictionary = GameData.get_card(card_id)
	var tpl: Dictionary = card.unit.duplicate(true)
	tpl["name"] = card.name
	tpl["short_name"] = card.get("short_name", card.name)
	tpl["emblem"] = card.emblem
	return tpl


func _play_from_card(sim: BattleSim, card_id: String, lane: int, index: int = 0) -> bool:
	if index >= sim.hand.size():
		sim.hand.resize(index + 1)
	sim.hand[index] = card_id
	return sim.play_card(index, lane)


func _bot_play_step(sim: BattleSim) -> void:
	# 贪心出牌机器人：优先补到敌方人数较多或我方人数较少的战线，觉醒满了就放
	var loops := 0
	while loops < 12 and not sim.finished:
		loops += 1
		var played := false
		for hi in range(sim.hand.size()):
			var card: Dictionary = GameData.get_card(str(sim.hand[hi]))
			if sim.energy < int(card.get("cost", 0)):
				continue
			var best_lane := -1
			var best_score := 9999.0
			for lane in range(3):
				if card.get("type", "") == "unit" and sim.get_lane_units(lane, 0).size() >= int(GameData.balance.lane_capacity):
					continue
				var score := float(sim.get_lane_units(lane, 0).size()) * 2.0 - float(sim.get_lane_units(lane, 1).size()) * 1.5
				# 法术优先砸向有敌人的战线
				if card.get("type", "") == "spell" and sim.get_lane_units(lane, 1).is_empty():
					score += 5.0
				if score < best_score:
					best_score = score
					best_lane = lane
			if best_lane < 0:
				continue
			if sim.play_card(hi, best_lane):
				played = true
				break
		if not played:
			break
	if sim.awakening_ready and not sim.finished:
		sim.activate_awakening()


func _bot_autoplay(sim: BattleSim, max_ticks: int = 1400) -> void:
	var guard := 0
	while not sim.finished and guard < max_ticks:
		guard += 1
		_bot_play_step(sim)
		if sim.finished:
			break
		sim.tick()
	sim.drain_events()


func _state_summary(sim: BattleSim) -> Dictionary:
	var lanes_desc: Array = []
	for lane in range(3):
		for side in range(2):
			var arr: Array = []
			for u in sim.get_lane_units(lane, side):
				arr.append("%d:%d:%d:%d:%d" % [u.uid, u.hp, u.max_hp, u.shield, u.atk])
			lanes_desc.append(arr)
	return {
		"tick": sim.tick_index, "player_hp": sim.player_hp, "enemy_hp": sim.enemy_hp,
		"energy": sim.energy, "hand": sim.hand.duplicate(), "awakening": sim.awakening_charge,
		"lanes": lanes_desc, "finished": sim.finished, "victory": sim.victory,
	}


# ============================================================
# 1. 数据校验
# ============================================================

func test_data_validation() -> void:
	_check(GameData.loaded, "GameData 应加载成功")
	_eq(GameData.validation_errors.size(), 0, "数据校验错误数")
	if not GameData.validation_errors.is_empty():
		print("    errors: ", GameData.validation_errors)
	_eq(GameData.gods.size(), 2, "主神数量")
	_eq(GameData.cards.size(), 24, "卡牌数量")
	_eq(GameData.relics.size(), 10, "遗物数量")
	_eq(GameData.chapter.layers.size(), 8, "地图层数")
	_eq(GameData.chapter.encounters.size(), 6, "遭遇战数量")
	_check(GameData.chapter.encounters.has("boss_1"), "应包含 Boss 战")
	for god_id in GameData.god_order:
		var god: Dictionary = GameData.gods[god_id]
		_eq(god.card_pool.size(), 12, "主神 %s 卡池数量" % god_id)
		_eq(god.starter_deck.size(), 8, "主神 %s 初始牌组" % god_id)
		for cid in god.starter_deck:
			_check(GameData.cards.has(cid), "初始牌 %s 应存在" % cid)


# ============================================================
# 2. 存档
# ============================================================

func test_save_roundtrip() -> void:
	SaveManager.reset_all()
	_check(RunManager.new_run("zeus", 12345), "创建新试炼")
	_eq(RunManager.run.gold, 25, "初始金币")
	_eq(RunManager.run.deck.size(), 8, "初始牌组 8 张")
	var node_id := str(RunManager.current_layer_nodes()[0].id)
	_check(RunManager.select_node(node_id), "选择第一层节点")
	_check(SaveManager.has_run(), "存档应包含当前试炼")

	# JSON 往返
	var run_dict: Dictionary = RunManager.run.to_dict()
	var json_text := JSON.stringify(run_dict)
	var parsed = JSON.parse_string(json_text)
	_check(parsed is Dictionary, "存档 JSON 可解析")
	var restored := RunState.from_dict(parsed)
	_eq(restored.seed, RunManager.run.seed, "seed 一致")
	_eq(restored.god_id, RunManager.run.god_id, "god_id 一致")
	_eq(restored.hp, RunManager.run.hp, "hp 一致")
	_eq(restored.gold, RunManager.run.gold, "gold 一致")
	_eq(restored.deck.size(), RunManager.run.deck.size(), "deck 一致")
	_eq(restored.layer_index, RunManager.run.layer_index, "layer_index 一致")
	_eq(restored.pending_node.get("id", ""), RunManager.run.pending_node.get("id", ""), "pending_node 一致")
	_eq(restored.map_layers.size(), 8, "地图层数保留")

	# 损坏主存档时从备份恢复
	SaveManager.write_save()   # 再写一次，使 .bak 保存上一步状态
	var f := FileAccess.open(SaveManager._save_path(), FileAccess.WRITE)
	f.store_string("{ 这不是合法 JSON ")
	f.close()
	_check(FileAccess.file_exists(SaveManager._bak_path()), "应存在备份存档")
	SaveManager.load_save()
	_check(SaveManager.has_run(), "损坏后应从备份恢复试炼")
	SaveManager.load_run()
	var restored_backup := RunState.from_dict(SaveManager.load_run())
	_eq(restored_backup.god_id, "zeus", "备份恢复的主神")
	_eq(restored_backup.map_layers.size(), 8, "备份恢复地图")

	# 设置与 meta
	SaveManager.set_setting("bgm", 0.5)
	SaveManager.set_setting("screen_shake", false)
	SaveManager.set_setting("vibration", false)
	SaveManager.set_meta_value("tutorial_done", true)
	SaveManager.load_save()
	_eq(float(SaveManager.get_setting("bgm", 0.8)), 0.5, "设置持久化")
	_eq(bool(SaveManager.get_setting("screen_shake", true)), false, "屏幕震动设置持久化")
	_eq(bool(SaveManager.get_setting("vibration", true)), false, "触感反馈设置持久化")
	_check(SaveManager.is_tutorial_done(), "教学标记持久化")
	RunManager.run = null
	SaveManager.reset_all()
	SaveManager.load_save()
	_check(not SaveManager.has_run(), "重置后无试炼")
	_eq(bool(SaveManager.get_setting("screen_shake", false)), true, "重置后屏幕震动恢复默认开启")
	_eq(bool(SaveManager.get_setting("vibration", false)), true, "重置后触感反馈恢复默认开启")


# ============================================================
# 3. 出牌规则
# ============================================================

func test_play_card_rules() -> void:
	var sim := _new_sim("zeus", "battle_1", 42)
	_eq(sim.energy, 4, "初始能量 4")
	_eq(sim.hand.size(), 4, "初始手牌 4")
	_eq(sim.draw_pile.size(), 4, "初始抽牌堆 4")
	_check(sim.can_play_card(0, 1), "第 0 张牌可打到中路")
	_check(not sim.can_play_card(0, -1), "非法战线 -1")
	_check(not sim.can_play_card(0, 3), "非法战线 3")
	_check(not sim.can_play_card(99, 1), "非法手牌索引")
	_eq(sim.play_card(0, 3), false, "打到非法战线失败")

	# 能量不足
	sim.hand[0] = "zeus_thunder_titan"
	sim.energy = 5
	_check(not sim.play_card(0, 0), "能量不足不能出牌")
	sim.energy = 6
	_check(sim.play_card(0, 0), "能量足够可打出")
	_eq(sim.energy, 0, "出牌扣除费用")
	_eq(sim.get_lane_units(0, 0).size(), 1, "单位进入所选战线")
	_check(sim.discard_pile.has("zeus_thunder_titan"), "打出的牌进入弃牌堆")

	# 战线站位上限
	for _i in range(5):
		sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_spearman"), false)
	_eq(sim.get_lane_units(0, 0).size(), 5, "战线最多 5 个单位（含溢出的第 6 个被拒绝）")
	sim.hand[0] = "zeus_spearman"
	sim.energy = 10
	_check(not sim.play_card(0, 0), "满员战线不能再放单位")
	sim.hand[0] = "zeus_fallbolt"
	_check(sim.play_card(0, 0), "满员战线仍可释放法术")
	_eq(sim.get_lane_units(0, 0).size(), 5, "法术不占站位")

	# 抽牌洗回弃牌堆
	var sim2 := _new_sim("zeus", "battle_1", 7)
	sim2.draw_pile = []
	var discard_count: int = sim2.discard_pile.size()
	sim2.hand = []
	sim2.discard_pile = ["zeus_spearman", "zeus_archer"]
	sim2._draw_cards(1)
	_eq(sim2.hand.size(), 1, "弃牌堆洗回后抽 1 张")
	_eq(sim2.discard_pile.size(), 0, "洗回后弃牌堆清空")
	_eq(sim2.draw_pile.size(), 1, "抽牌堆剩余 1 张")
	if discard_count < 0:
		print("")


# ============================================================
# 4. 战斗基础与关键词
# ============================================================

func test_combat_mechanics() -> void:
	# 远程弓手对位小妖：应先手击杀并幸存
	var sim := _new_sim("zeus", "battle_1", 1)
	sim.waves = []
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_archer"), false)
	sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	for _i in range(10):
		sim.tick()
	var p0: Array = sim.get_lane_units(0, 0)
	_eq(sim.get_lane_units(0, 1).size(), 0, "弓手 2 次攻击击杀小妖")
	_eq(p0.size(), 1, "弓手存活")
	if p0.size() == 1:
		_eq(p0[0].hp, 2, "弓手被小妖攻击一次后剩余 2 血")

	# 远程可从后排攻击；近战后排不能隔着前排出手
	sim = _new_sim("zeus", "battle_1", 2)
	sim.waves = []
	var guard_u: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_thunder_guard"), false)
	var archer_u: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_archer"), false)
	var spear_u: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 1, _card_tpl("zeus_spearman"), false)
	var guard2_u: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 1, _card_tpl("zeus_thunder_guard"), false)
	_check(guard_u != null and archer_u != null and spear_u != null and guard2_u != null, "生成测试单位")
	var enemy0: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	var enemy1: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 1, GameData.get_unit("imp_guard"), true)
	for _i in range(4):
		sim.tick()
	# 4 拍后：弓手(间隔4)与雷盾(间隔4)都出手，合计打掉小妖 5 点生命；1 路只有前排枪兵出手
	_check(enemy0 == null or enemy0.hp <= 1 or not enemy0.alive, "弓手与雷盾合计打出 5 点伤害")
	_eq(enemy1.hp + enemy1.shield, 13, "1 路近战枪兵被前排挡住，敌方妖盾卫只被枪兵打掉 2 点护盾")
	_check(guard2_u.timer == 0, "被挡住的后排近战攻击计时停在 0")
	_check(spear_u.hp == 1, "枪兵遭到敌方妖盾卫反击后剩余 1 点生命")

	# 溅射：击杀前排后对第二名敌人造成 50% 伤害
	sim = _new_sim("zeus", "battle_1", 3)
	sim.waves = []
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_chariot"), false)
	sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	var imp_b: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	for _i in range(4):
		sim.tick()
	_check(imp_b != null and imp_b.hp == 3, "溅射对身后小妖造成 3 点伤害")

	# 连击：对同一目标追加 50% 伤害
	sim = _new_sim("zeus", "battle_1", 4)
	sim.waves = []
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_ares_shade"), false)
	var eguard: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp_guard"), true)
	for _i in range(4):
		sim.tick()
	# 7 点主伤害：护盾 3 吸收 3，生命 12→8；连击 3 点：生命 8→5
	_eq(eguard.hp, 5, "连击追加 3 点伤害后妖盾卫剩余生命")
	_eq(eguard.shield, 0, "护盾先被消耗")

	# 治疗：每 4 拍为同路血量比例最低的友方恢复攻击力数值
	sim = _new_sim("nuwa", "battle_1", 5)
	sim.waves = []
	var ally: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("nuwa_kunlun_guard"), false)
	ally.hp = 2
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("nuwa_snake_maid"), false)
	for _i in range(4):
		sim.tick()
	_eq(ally.hp, 5, "灵蛇侍女第 4 拍治疗友方 3 点生命")

	# 亡语：泥人小兵召唤衍生物
	sim = _new_sim("nuwa", "battle_1", 6)
	sim.waves = []
	var mud: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 2, _card_tpl("nuwa_mudman"), false)
	sim._deal_damage(mud, 99, 1, false)
	sim._cleanup_all_lanes()
	var lane2: Array = sim.get_lane_units(2, 0)
	_eq(lane2.size(), 1, "泥人亡语召唤 1 个衍生物")
	if lane2.size() == 1:
		_eq(lane2[0].name, "泥人", "衍生物为泥人")

	# 亡语：雷云巨人阵亡对全体敌人造成 3 点伤害
	sim = _new_sim("zeus", "battle_1", 7)
	sim.waves = []
	var titan: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_thunder_titan"), false)
	var e1: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 1, GameData.get_unit("imp"), true)
	var e2: UnitState = sim._spawn(BattleSim.SIDE_ENEMY, 2, GameData.get_unit("imp"), true)
	sim._deal_damage(titan, 999, 1, false)
	sim._cleanup_all_lanes()
	_eq(e1.hp, 3, "雷云巨人亡语伤害 1 路小妖")
	_eq(e2.hp, 3, "雷云巨人亡语伤害 2 路小妖")

	# 前排阵亡后后排补位并可立即出手
	sim = _new_sim("zeus", "battle_1", 8)
	sim.waves = []
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_hermes"), false)
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_spearman"), false)
	sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("fallen_guard"), true)
	sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("fallen_guard"), true)
	for _i in range(40):
		sim.tick()
		# 只验证不崩溃并发生补位：玩家单位数量<=2，敌方也可能有损失
		_check(sim.get_lane_units(0, 0).size() <= 2, "补位过程战线不超过容量")


# ============================================================
# 5. 主神觉醒
# ============================================================

func test_awakening() -> void:
	# 宙斯：全体 8 点伤害 + 我方单位后续 2 次攻击附带溅射
	var sim := _new_sim("zeus", "battle_1", 11)
	sim.waves = []
	sim._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp_guard"), true)
	sim._spawn(BattleSim.SIDE_ENEMY, 2, GameData.get_unit("imp"), true)
	var tank: UnitState = sim._spawn(BattleSim.SIDE_PLAYER, 1, _card_tpl("zeus_thunder_guard"), false)
	sim._add_awakening(100.0)
	_check(sim.awakening_ready, "充能满 100 后觉醒就绪")
	_check(sim.activate_awakening(), "释放宙斯觉醒")
	_eq(sim.awakening_charge, 0.0, "释放后觉醒槽清空")
	_check(not sim.awakening_ready, "释放后需重新充能")
	# 妖盾卫：护盾 3 吸收 3，生命 12→7；小妖 6→被击杀
	var g: UnitState = sim.get_lane_units(0, 1)[0] if not sim.get_lane_units(0, 1).is_empty() else null
	_check(g != null and g.hp == 7, "宙斯觉醒对妖盾卫造成 8 点伤害（护盾吸收 3 后生命 7）")
	_eq(sim.get_lane_units(2, 1).size(), 0, "宙斯觉醒击杀 2 路小妖")
	_eq(tank.splash_buff, 2, "我方单位获得 2 次溅射强化")

	# 女娲：回血主神 20%，全体友方治疗 8 + 护盾 6，每路召唤 1 个五色石灵
	var sim2 := _new_sim("nuwa", "battle_1", 12, {"god_hp": 50})
	sim2.waves = []
	sim2._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)   # 占用 0 路一个敌方位置，不影响我方
	var u: UnitState = sim2._spawn(BattleSim.SIDE_PLAYER, 1, _card_tpl("nuwa_mudman"), false)
	u.hp = 1
	sim2._add_awakening(100.0)
	_check(sim2.activate_awakening(), "释放女娲觉醒")
	_eq(sim2.player_hp, 50 + int(ceil(110 * 0.2)), "女娲觉醒恢复主神 20% 最大生命")
	if sim2.get_lane_units(1, 0).size() > 0:
		_eq(sim2.get_lane_units(1, 0)[0].hp, 2, "泥人被治疗回满（治疗不溢出）")
		_eq(sim2.get_lane_units(1, 0)[0].shield, 6, "泥人获得 6 点护盾")
	for lane in range(3):
		_eq(sim2.get_lane_units(lane, 0).size(), 2 if lane == 1 else 1, "每路召唤 1 个五色石灵（%d 路）" % lane)

	# 觉醒充能规则：伤害、击杀、主神受伤
	var sim3 := _new_sim("zeus", "battle_1", 13)
	sim3.waves = []
	var enemy_imp: UnitState = sim3._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	sim3._deal_damage(enemy_imp, 5, BattleSim.SIDE_PLAYER, true)
	_eq(sim3.awakening_charge, 5.0, "造成 5 点伤害充能 5")
	sim3._deal_damage(enemy_imp, 5, BattleSim.SIDE_PLAYER, true)
	_eq(sim3.awakening_charge, 5.0 + 1.0 + 8.0, "击杀额外 +8 觉醒（溢出伤害不计）")
	sim3._damage_god(6)
	_eq(sim3.awakening_charge, 14.0 + 12.0, "主神每受 1 点伤害充能 2")


# ============================================================
# 6. 遗物
# ============================================================

func test_relics() -> void:
	var sim := _new_sim("zeus", "battle_1", 21, {"relics": ["olympus_badge", "fate_spindle", "war_horn", "thunder_hammer", "golden_apple"]})
	_eq(sim.energy, 6, "奥林匹斯徽章：初始能量 +2")
	_eq(sim.hand.size(), 5, "命运纺锤：初始手牌 +1")
	sim.waves = []
	sim.energy = 10
	_check(_play_from_card(sim, "zeus_spearman", 0, 0), "打出枪兵")
	_check(_play_from_card(sim, "zeus_spearman", 0, 0), "同路再打出一名枪兵")
	var units: Array = sim.get_lane_units(0, 0)
	_eq(units[0].atk, 4, "战争号角：每路首个单位攻击 +2")
	_eq(units[1].atk, 2, "战争号角：同路第二个单位不加攻")
	_eq(sim._unit_damage(units[0]), 5, "雷霆神锤：每次攻击额外 1 点伤害")
	sim._add_awakening(8.0)
	_check(absf(sim.awakening_charge - 10.0) < 0.001, "金苹果：觉醒充能 +25%（8 → 10）")

	# 泰坦枷锁
	var sim2 := _new_sim("zeus", "battle_1", 22, {"relics": ["titan_chains"]})
	sim2.waves = []
	var imp: UnitState = sim2._spawn(BattleSim.SIDE_ENEMY, 0, GameData.get_unit("imp"), true)
	_eq(imp.max_hp, 5, "泰坦枷锁：小妖最大生命 6 → 5")
	var sim3 := _new_sim("zeus", "boss_1", 23, {"relics": ["titan_chains"]})
	var boss_base_hp := int(GameData.chapter.encounters.boss_1.core_hp)
	_eq(sim3.enemy_max_hp, roundi(float(boss_base_hp) * 0.95), "泰坦枷锁：Boss 最大生命 %d → 95%%" % boss_base_hp)

	# 凤凰羽：每场一次致命保护
	var sim4 := _new_sim("zeus", "battle_1", 24, {"relics": ["phoenix_feather"], "god_hp": 10})
	sim4._damage_god(10)
	_eq(sim4.player_hp, 20, "凤凰羽触发：保留生命并恢复 20% 最大生命")
	_check(sim4.phoenix_used, "凤凰羽已消耗")
	sim4._damage_god(999)
	_eq(sim4.player_hp, 0, "凤凰羽每场只触发一次")

	# 旅者草鞋 / 丰饶之角 / 神谕卷轴（流程类遗物）
	SaveManager.reset_all()
	RunManager.new_run("zeus", 4242)
	RunManager.run.relics = ["traveler_sandals", "horn_plenty"]
	RunManager.run.hp = 50
	RunManager.run.layer_index = 0
	RunManager.run.pending_node = RunManager.current_layer_nodes()[0].duplicate(true)
	RunManager.resolve_battle(true, {"god_hp": 50, "ticks": 100, "damage_dealt": 100})
	var gold_after := RunManager.run.gold
	# 初始 25 + 战斗金币 15~25 + 丰饶之角 10
	_check(gold_after >= 25 + 15 + 10 and gold_after <= 25 + 25 + 10, "丰饶之角：战斗金币额外 +10（当前 %d）" % gold_after)
	_eq(RunManager.run.hp, 53, "旅者草鞋：经过节点恢复 3 点生命")
	RunManager.run = null
	SaveManager.reset_all()


# ============================================================
# 7. Boss 阶段与超时
# ============================================================

func test_boss_and_overtime() -> void:
	# Boss 三阶段与裂隙
	var sim := _new_sim("zeus", "boss_1", 31)
	sim.waves = []
	_eq(sim.enemy_max_hp, int(GameData.chapter.encounters.boss_1.core_hp), "Boss 初始生命等于配置")
	_check(sim.boss_active, "Boss 战启用 Boss 逻辑")
	sim.enemy_hp = int(sim.enemy_max_hp * 0.65)   # 低于 66% 阈值
	sim.drain_events()
	sim.tick()
	_eq(sim.boss_phase, 1, "生命低于 66% 进入第 2 阶段")
	var evs: Array = sim.drain_events()
	_check(_has_event(evs, "boss_phase", "phase", 2), "发出第 2 阶段事件")
	var hp_before := sim.player_hp
	sim.enemy_hp = int(sim.enemy_max_hp * 0.30)   # 低于 33% 阈值
	sim.tick()
	_eq(sim.boss_phase, 2, "生命低于 33% 进入第 3 阶段")
	evs = sim.drain_events()
	_check(_has_event(evs, "boss_skill", "kind", "rift"), "进入第 3 阶段释放混沌裂隙")
	var rift_amount := int(GameData.chapter.encounters.boss_1.boss.rift_damage)
	_check(sim.player_hp <= hp_before - rift_amount, "混沌裂隙对主神造成 %d 点伤害" % rift_amount)
	# 第 3 阶段持续召唤小妖
	for _i in range(30):
		sim.tick()
	var enemy_count := 0
	for lane in range(3):
		enemy_count += sim.get_lane_units(lane, 1).size()
	_check(enemy_count > 0, "Boss 会持续召唤小妖")

	# 超时神罚：第 600 拍开始，每 2 拍双方各损失 2 点
	var sim2 := _new_sim("zeus", "battle_1", 32)
	sim2.waves = []
	sim2.tick_index = 599
	var e_before := sim2.enemy_hp
	var p_before := sim2.player_hp
	sim2.tick()   # 600
	sim2.tick()   # 601
	sim2.tick()   # 602 → 神罚触发
	_check(sim2.overtime_active, "第 600 拍后进入神罚")
	_eq(sim2.enemy_hp, e_before - 2, "神罚对敌方核心造成 2 点伤害")
	_eq(sim2.player_hp, p_before - 2, "神罚对主神造成 2 点伤害（同时获得觉醒充能）")
	_check(sim2.awakening_charge >= 4.0, "神罚受伤也计入觉醒充能")


func _has_event(events: Array, type: String, key: String, value) -> bool:
	for e in events:
		if e.get("type", "") == type and e.get(key, null) == value:
			return true
	return false


# ============================================================
# 8. 胜负判定
# ============================================================

func test_win_lose() -> void:
	# 击破核心获胜
	var sim := _new_sim("zeus", "battle_1", 41)
	sim.waves = []
	sim.enemy_hp = 1
	sim._spawn(BattleSim.SIDE_PLAYER, 0, _card_tpl("zeus_spearman"), false)
	for _i in range(6):
		sim.tick()
	_check(sim.finished, "击破核心后战斗结束")
	_check(sim.victory, "击破核心判定胜利")
	_check(_has_event(sim.drain_events(), "battle_ended", "victory", true), "发出胜利事件")

	# 主神生命归零失败
	var sim2 := _new_sim("zeus", "battle_1", 42, {"god_hp": 2})
	sim2.waves = []
	sim2._spawn(BattleSim.SIDE_ENEMY, 1, GameData.get_unit("imp"), true)
	for _i in range(8):
		sim2.tick()
	_check(sim2.finished and not sim2.victory, "主神倒下判定失败")

	# 凤凰羽可以阻止失败
	var sim3 := _new_sim("zeus", "battle_1", 43, {"god_hp": 2, "relics": ["phoenix_feather"]})
	sim3.waves = []
	sim3._spawn(BattleSim.SIDE_ENEMY, 1, GameData.get_unit("imp"), true)
	for _i in range(6):
		sim3.tick()
	_check(not sim3.finished, "凤凰羽触发后战斗继续")
	_eq(sim3.player_hp, 20, "凤凰羽将主神生命恢复到 20")


# ============================================================
# 9. 确定性
# ============================================================

func test_determinism() -> void:
	var a := _new_sim("zeus", "battle_3", 777)
	var b := _new_sim("zeus", "battle_3", 777)
	for _i in range(400):
		if a.finished:
			break
		_bot_play_step(a)
		if not a.finished:
			a.tick()
		_bot_play_step(b)
		if not b.finished:
			b.tick()
		a.drain_events()
		b.drain_events()
	_check(a.finished, "固定种子机器人可打完普通战斗")
	var sa := _state_summary(a)
	var sb := _state_summary(b)
	_check(JSON.stringify(sa) == JSON.stringify(sb), "相同种子与相同操作得到完全一致的状态")
	_check(sa.player_hp > 0, "宙斯初始牌组可击败 battle_3（剩余生命 %d）" % int(sa.player_hp))


# ============================================================
# 10. 返回键与生命周期
# ============================================================

func test_back_navigation_lifecycle() -> void:
	_eq(SceneRouter.default_back_target("main_menu"), "quit", "主菜单按返回键退出")
	_eq(SceneRouter.default_back_target("map"), "main_menu", "地图按返回键回主菜单")
	_eq(SceneRouter.default_back_target("god_select"), "main_menu", "主神选择按返回键回主菜单")
	_eq(SceneRouter.default_back_target("settings"), "main_menu", "设置按返回键默认回主菜单")
	_eq(SceneRouter.default_back_target("result"), "main_menu", "结算按返回键回主菜单")
	_eq(SceneRouter.default_back_target("battle"), "", "战斗返回键交由界面处理")
	_eq(SceneRouter.default_back_target("reward"), "", "奖励选择中返回键不跳过")
	_eq(SceneRouter.default_back_target("shop"), "", "商店中返回键不跳过")
	# 失焦暂停 BGM，回到前台恢复
	AudioManager._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	_check(AudioManager.is_bgm_paused(), "失焦时暂停 BGM")
	AudioManager._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_check(not AudioManager.is_bgm_paused(), "回到前台后恢复 BGM")
	AudioManager._notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	_check(AudioManager.is_bgm_paused(), "切后台时暂停 BGM")
	AudioManager._notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	_check(not AudioManager.is_bgm_paused(), "回到前台后恢复 BGM（应用恢复）")


# ============================================================
# 11. 整局流程冒烟
# ============================================================

func test_full_run_zeus() -> void:
	_run_full_flow("zeus", 20261227)


func test_full_run_nuwa() -> void:
	_run_full_flow("nuwa", 88990011)


func _run_full_flow(god_id: String, seed_num: int) -> void:
	SaveManager.reset_all()
	SaveManager.load_save()
	RunManager.run = null
	_check(RunManager.new_run(god_id, seed_num), "创建试炼（%s）" % god_id)
	var steps := 0
	var battles_played := 0
	var reached_boss := false
	while RunManager.run != null and steps < 80:
		steps += 1
		var run: RunState = RunManager.run
		if not run.pending_reward.is_empty():
			var pr: Dictionary = run.pending_reward
			if bool(pr.get("final", false)):
				reached_boss = true
			var cards_choices: Array = pr.get("card_choices", [])
			if not cards_choices.is_empty():
				_check(RunManager.choose_reward_card(str(cards_choices[0])), "领取卡牌奖励")
			var relic_choices: Array = pr.get("relic_choices", [])
			if not relic_choices.is_empty():
				_check(RunManager.choose_reward_relic(str(relic_choices[0])), "领取遗物奖励")
			_check(RunManager.reward_done(), "奖励应已领取完毕")
			var next_scene := RunManager.claim_reward()
			if next_scene == "result":
				break
			continue
		if not run.pending_node.is_empty():
			var node: Dictionary = run.pending_node
			var ntype := str(node.get("type", ""))
			if ntype in ["battle", "elite", "boss"]:
				if ntype == "boss":
					reached_boss = true
				var cfg := RunManager.build_battle_config()
				var sim := BattleSim.new()
				sim.setup(GameData.get_battle_data(), cfg)
				_bot_autoplay(sim, 1400)
				battles_played += 1
				print("    [%s] 战斗 %s（%s）：%s，主神剩余 %d，耗时 %d 拍" % [
					god_id, str(node.get("title", ntype)), ntype, "胜利" if sim.victory else "失败", sim.player_hp, sim.tick_index])
				RunManager.resolve_battle(sim.victory, {
					"god_hp": sim.player_hp, "ticks": sim.tick_index,
					"damage_dealt": int(sim.stats.damage_dealt),
				})
				if RunManager.run == null:
					break
			elif ntype == "event":
				var res: Dictionary = RunManager.apply_event_option(0)
				if not bool(res.get("ok", false)):
					res = RunManager.apply_event_option(1)
				_check(bool(res.get("ok", false)), "事件选项应可执行")
				# 同一节点不可重复结算：再次进入应直接显示结果
				_check(not run.pending_node.get("event_result", {}).is_empty(), "事件结果应写入存档")
				RunManager.finish_nonbattle_node()
			elif ntype == "shop":
				var shop_before: Dictionary = RunManager.shop_state()
				_check(not shop_before.is_empty(), "商店应有商品")
				# 尝试买第一件买得起的卡牌，再免费/付费刷新一次
				for i in range(shop_before.items.size()):
					var it: Dictionary = shop_before.items[i]
					if it.kind == "card" and RunManager.run.gold >= int(it.price):
						RunManager.shop_buy(i)
						break
				var refresh_res: Dictionary = RunManager.shop_refresh()
				_check(bool(refresh_res.get("ok", false)) or RunManager.run.gold < int(GameData.balance.shop.refresh_cost), "商店刷新逻辑正常")
				RunManager.shop_leave()
			elif ntype == "rest":
				RunManager.rest_choose("heal")
			else:
				_check(false, "未知节点类型 %s" % ntype)
				break
			continue
		# 在地图上选择第一个可选节点
		var nodes: Array = RunManager.current_layer_nodes()
		_check(not nodes.is_empty(), "当前层应有可选节点")
		if nodes.is_empty():
			break
		_check(RunManager.select_node(str(nodes[0].id)), "选择节点 %s" % str(nodes[0].get("title", "")))
	# 校验整局结果落盘
	_check(RunManager.run == null, "整局流程应在限定步数内结束（steps=%d）" % steps)
	_check(not RunManager.last_result.is_empty(), "应产生结算结果")
	_check(reached_boss, "应抵达 Boss 层")
	if not RunManager.last_result.is_empty():
		print("    [%s] 试炼结束：%s，止步/通关第 %d 层，胜利场次 %d，金币 %d" % [
			god_id, "通关" if bool(RunManager.last_result.victory) else "失败",
			int(RunManager.last_result.layer_reached), battles_played, int(RunManager.last_result.gold)])
	SaveManager.load_save()
	_check(not SaveManager.has_run(), "结束后存档中不应残留进行中的试炼")
	_check(int(SaveManager.get_meta_value("total_runs", 0)) >= 1, "全局试炼次数应增加")
	RunManager.last_result = {}
