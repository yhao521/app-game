extends Node
## UI 冒烟测试：在无头模式下逐个实例化界面场景并触发关键交互，
## 验证所有界面脚本可编译、_ready 可执行、核心交互不报运行时错误。
##   godot --headless --path . res://tests/ui_smoke.tscn
## 注意：不触发 SceneRouter 跳转（那会替换当前测试场景）。

const TEST_SAVE := "user://ui_smoke.json"

var _errors := 0
var _steps := 0


func _ready() -> void:
	SaveManager._path_override = TEST_SAVE
	_cleanup()
	SaveManager.reset_all()
	RunManager.run = null
	RunManager.last_result = {}
	SaveManager.load_save()

	await _case_main_menu_no_save()
	await _case_god_select()
	await _case_map_and_battle_zeus()
	await _case_normal_reward()
	await _case_elite_reward()
	await _case_event()
	await _case_shop()
	await _case_rest()
	await _case_boss_and_final_reward()
	await _case_main_menu_with_save()
	await _case_nuwa_battle_and_defeat()
	await _case_settings()

	_cleanup()
	print("")
	print("UI 冒烟测试完成：%d 个步骤，%d 个失败" % [_steps, _errors])
	get_tree().quit(0 if _errors == 0 else 1)


func _cleanup() -> void:
	for p in [TEST_SAVE, TEST_SAVE + ".bak", TEST_SAVE + ".tmp"]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(p))


func _ok(cond: bool, msg: String) -> void:
	_steps += 1
	if not cond:
		_errors += 1
		print("  [UI FAIL] ", msg)


func _open(key: String, frames: int = 3) -> Control:
	var scene: PackedScene = load("res://scenes/%s.tscn" % key)
	var inst: Control = scene.instantiate()
	add_child(inst)
	for _i in range(frames):
		await get_tree().process_frame
	return inst


func _close(inst: Node) -> void:
	if is_instance_valid(inst):
		inst.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame


func _find_node(ntype: String) -> bool:
	var run: RunState = RunManager.run
	for li in range(run.map_layers.size()):
		for n in run.map_layers[li]:
			if str(n.get("type", "")) == ntype:
				run.layer_index = li
				run.pending_node = {}
				return RunManager.select_node(str(n.get("id", "")))
	return false


# ------------------------------------------------------------

func _case_main_menu_no_save() -> void:
	var s := await _open("main_menu")
	_ok(is_instance_valid(s) and is_inside_tree(), "主菜单实例化")
	await _close(s)


func _case_god_select() -> void:
	var s := await _open("god_select")
	_ok(s.get_child_count() > 0, "主神选择界面已构建")
	await _close(s)
	_ok(RunManager.new_run("zeus", 123456), "创建宙斯试炼")


func _case_map_and_battle_zeus() -> void:
	var m := await _open("map")
	_ok(m.get_child_count() > 0, "地图界面已构建")
	await _close(m)

	_ok(_find_node("battle"), "选中普通战斗节点")
	var b := await _open("battle")
	var sim: BattleSim = b.sim
	_ok(sim != null, "战斗模拟已创建")
	if sim == null:
		await _close(b)
		return
	# 首次进入应弹出教学
	_ok(b._tutorial_open, "首次战斗弹出新手引导")
	b._on_tutorial_next()
	await get_tree().process_frame
	b._on_tutorial_next()
	await get_tree().process_frame
	b._on_tutorial_next()
	await get_tree().process_frame
	_ok(not b._tutorial_open, "教学关闭")
	_ok(SaveManager.is_tutorial_done(), "教学完成写入存档")

	# 出牌
	sim.energy = 10
	b._refresh_all()
	await get_tree().process_frame
	var before_hand := sim.hand.size()
	b._try_play(0, 1)
	await get_tree().process_frame
	_ok(sim.hand.size() == before_hand - 1, "战斗界面出牌后手牌减少")

	# 觉醒按钮
	sim._add_awakening(float(sim.awakening_max))
	b._refresh_all()
	await get_tree().process_frame
	_ok(not b._awaken_btn.disabled, "觉醒满后按钮可用")
	b._on_awaken_pressed()
	await get_tree().process_frame
	_ok(sim.awakening_charge < float(sim.awakening_max), "觉醒释放后充能清空")

	# 速度与暂停
	b._on_speed_pressed()
	_ok(b._speed > 1.5, "速度切换为 ×2")
	b._on_pause_pressed()
	await get_tree().process_frame
	_ok(b._paused, "暂停生效")
	_ok(b._pause_layer != null, "暂停遮罩已创建")

	# 返回键：暂停中先恢复战斗，战斗中再弹出暂停
	_ok(b.handle_back_request(), "战斗界面处理返回键")
	await get_tree().process_frame
	_ok(not b._paused, "暂停中按返回键恢复战斗")
	b.handle_back_request()
	await get_tree().process_frame
	_ok(b._paused, "战斗中按返回键弹出暂停")
	b.handle_back_request()
	await get_tree().process_frame
	_ok(not b._paused, "再次按返回键恢复战斗")

	# 切后台自动暂停
	b.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await get_tree().process_frame
	_ok(b._paused, "切后台自动暂停战斗")
	b.handle_back_request()
	await get_tree().process_frame
	_ok(not b._paused, "回到前台后恢复战斗")

	# 屏幕震动开关
	SaveManager.set_setting("screen_shake", false)
	b._shake_screen(10.0)
	_ok(b._shake_tween == null, "关闭屏幕震动后不创建震动动画")
	SaveManager.set_setting("screen_shake", true)
	b._shake_screen(10.0)
	_ok(b._shake_tween != null, "开启屏幕震动后创建震动动画")
	await _close(b)


func _case_normal_reward() -> void:
	RunManager.resolve_battle(true, {"god_hp": 88, "ticks": 120, "damage_dealt": 200})
	var pr: Dictionary = RunManager.run.pending_reward
	_ok(not pr.is_empty() and not pr.card_choices.is_empty(), "普通战斗产生卡牌奖励")
	var s := await _open("reward")
	_ok(s.get_child_count() > 0, "奖励界面已构建")
	# 模拟三选一
	RunManager.choose_reward_card(str(pr.card_choices[0]))
	s._render()
	await get_tree().process_frame
	_ok(RunManager.reward_done(), "选牌后奖励完成")
	await _close(s)
	_ok(RunManager.claim_reward() == "map", "领取奖励返回地图")


func _case_elite_reward() -> void:
	_ok(_find_node("elite"), "选中精英节点")
	RunManager.resolve_battle(true, {"god_hp": 85, "ticks": 150, "damage_dealt": 300})
	var run: RunState = RunManager.run
	var pr: Dictionary = run.pending_reward
	_ok(not pr.relic_choices.is_empty(), "精英战产生遗物奖励")
	var s := await _open("reward")
	RunManager.choose_reward_card("")
	s._render()
	await get_tree().process_frame
	_ok(not RunManager.reward_done(), "放弃卡牌后仍需选择遗物")
	RunManager.choose_reward_relic(str(pr.relic_choices[0]))
	s._render()
	await get_tree().process_frame
	_ok(RunManager.reward_done(), "选完遗物奖励完成")
	await _close(s)
	_ok(RunManager.claim_reward() == "map", "精英奖励返回地图")


func _case_event() -> void:
	_ok(_find_node("event"), "选中奇遇节点")
	var s := await _open("event")
	_ok(s.get_child_count() > 0, "事件界面已构建")
	var ev: Dictionary = GameData.chapter.events.get(str(RunManager.run.pending_node.get("event_id", "")), {})
	var options: Array = ev.get("options", [])
	# 选一个当前金币够用的选项
	var pick := 0
	for i in range(options.size()):
		if int(options[i].get("requires_gold", 0)) <= RunManager.run.gold:
			pick = i
			break
	s._on_option(pick)
	await get_tree().process_frame
	await get_tree().process_frame
	_ok(not RunManager.run.pending_node.get("event_result", {}).is_empty(), "事件选项已结算并展示结果")
	await _close(s)
	RunManager.finish_nonbattle_node()


func _case_shop() -> void:
	_ok(_find_node("shop"), "选中商店节点")
	var s := await _open("shop")
	_ok(s.get_child_count() > 0, "商店界面已构建")
	var before_gold := RunManager.run.gold
	s._on_refresh()
	await get_tree().process_frame
	_ok(RunManager.run.gold <= before_gold, "商店刷新执行")
	# 移除服务弹窗（金币不足时只显示提示）
	s._on_remove_pressed(RunManager.shop_state().items.size() - 1)
	await get_tree().process_frame
	# 打开可选择的牌组弹窗并关闭
	UIKit.open_deck_popup(s, RunManager.run.deck, RunManager.run.relics, "选择要移除的卡牌", true, func(_idx: int): pass)
	await get_tree().process_frame
	await get_tree().process_frame
	await _close(s)
	RunManager.shop_leave()


func _case_rest() -> void:
	_ok(_find_node("rest"), "选中休整节点")
	var s := await _open("rest")
	_ok(s.get_child_count() > 0, "休整界面已构建")
	await _close(s)
	RunManager.rest_choose("heal")


func _case_boss_and_final_reward() -> void:
	_ok(_find_node("boss"), "选中 Boss 节点")
	var b := await _open("battle")
	_ok(b.sim != null and b.sim.boss_active, "Boss 战界面已构建")
	await _close(b)
	RunManager.resolve_battle(true, {"god_hp": 70, "ticks": 180, "damage_dealt": 500})
	_ok(bool(RunManager.run.pending_reward.get("final", false)), "Boss 战后标记通关奖励")
	var r := await _open("reward")
	_ok(r.get_child_count() > 0, "通关奖励界面已构建")
	await _close(r)
	_ok(RunManager.claim_reward() == "result", "通关后进入结算")
	var res := await _open("result")
	_ok(res.get_child_count() > 0, "胜利结算界面已构建")
	await _close(res)
	_ok(RunManager.run == null, "通关后清空当前试炼")
	RunManager.last_result = {}


func _case_main_menu_with_save() -> void:
	_ok(RunManager.new_run("zeus", 778899), "创建新试炼用于主菜单测试")
	var s := await _open("main_menu")
	_ok(s.get_child_count() > 0, "有存档时主菜单已构建")
	await _close(s)


func _case_nuwa_battle_and_defeat() -> void:
	_ok(RunManager.new_run("nuwa", 445566), "创建女娲试炼")
	_ok(_find_node("battle"), "选中女娲战斗节点")
	var b := await _open("battle")
	var sim: BattleSim = b.sim
	_ok(sim != null, "女娲战斗已创建")
	if sim != null:
		sim.energy = 10
		sim._add_awakening(float(sim.awakening_max))
		b._refresh_all()
		await get_tree().process_frame
		b._on_awaken_pressed()
		await get_tree().process_frame
		_ok(sim.awakening_charge < float(sim.awakening_max), "女娲觉醒释放")
	await _close(b)
	RunManager.resolve_battle(false, {})
	_ok(RunManager.run == null and not RunManager.last_result.is_empty(), "战败结算数据已生成")
	var res := await _open("result")
	_ok(res.get_child_count() > 0, "失败结算界面已构建")
	await _close(res)
	RunManager.last_result = {}


func _case_settings() -> void:
	var s := await _open("settings")
	_ok(s.get_child_count() > 0, "设置界面已构建")
	s._on_reset_tutorial()
	await get_tree().process_frame
	_ok(not SaveManager.is_tutorial_done(), "重置新手引导")

	# 屏幕震动开关
	_ok(bool(SaveManager.get_setting("screen_shake", true)), "默认开启屏幕震动")
	s._screen_shake_btn.pressed.emit()
	await get_tree().process_frame
	_ok(not bool(SaveManager.get_setting("screen_shake", true)), "设置界面可关闭屏幕震动")
	_ok("关" in s._screen_shake_btn.text, "屏幕震动按钮文字反映关闭状态")
	s._screen_shake_btn.pressed.emit()
	await get_tree().process_frame
	_ok(bool(SaveManager.get_setting("screen_shake", true)), "再次点击恢复屏幕震动")

	# 触感反馈开关
	_ok(bool(SaveManager.get_setting("vibration", true)), "默认开启触感反馈")
	s._vibration_btn.pressed.emit()
	await get_tree().process_frame
	_ok(not bool(SaveManager.get_setting("vibration", true)), "设置界面可关闭触感反馈")
	s._vibration_btn.pressed.emit()
	await get_tree().process_frame
	_ok(bool(SaveManager.get_setting("vibration", true)), "再次点击恢复触感反馈")
	await _close(s)
