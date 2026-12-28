class_name UIKit
extends RefCounted
## 通用 UI 工具：统一配色、字体排版、按钮/面板/进度条/卡牌样式与安全区适配。

# ---- 配色 ----
const BG_TOP := Color("#2a3170")
const BG_MID := Color("#191d45")
const BG_BOTTOM := Color("#0d0f24")
const PANEL := Color("#222850")
const PANEL_LIGHT := Color("#2e3768")
const PANEL_BORDER := Color("#48539a")
const TEXT := Color("#f7f2e3")
const TEXT_DIM := Color("#a9b1d8")
const GOLD := Color("#ffc94a")
const ORANGE := Color("#ff9d47")
const RED := Color("#ff5f6d")
const GREEN := Color("#4fd6a3")
const BLUE := Color("#5aa9ff")
const PURPLE := Color("#b388ff")
const DARK_TEXT := Color("#2a1c05")

const RARITY_NAMES := {"common": "普通", "rare": "稀有", "epic": "史诗"}
const RARITY_COLORS := {
	"common": Color("#9aa6cf"),
	"rare": Color("#5aa9ff"),
	"epic": Color("#c58bff"),
}
const KEYWORD_NAMES := {
	"ranged": "远程", "combo": "连击", "shield": "护盾", "heal": "治疗",
	"swift": "迅捷", "splash": "溅射",
}
const GOD_COLORS := {"zeus": Color("#3f7bff"), "nuwa": Color("#2fb98a")}


# ============================================================
# 基础样式
# ============================================================

static func flat_sb(bg: Color, radius: int = 24, border: int = 0, border_color: Color = Color.TRANSPARENT) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(radius)
	sb.set_border_width_all(border)
	sb.border_color = border_color
	return sb


static func panel_sb(bg: Color, radius: int = 28, border: int = 2, border_color: Color = PANEL_BORDER, pad_x: int = 20, pad_y: int = 16) -> StyleBoxFlat:
	var sb := flat_sb(bg, radius, border, border_color)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	return sb


static func panel(bg: Color = PANEL, radius: int = 28, border_color: Color = PANEL_BORDER, pad_x: int = 20, pad_y: int = 16) -> PanelContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", panel_sb(bg, radius, 2, border_color, pad_x, pad_y))
	return p


static func label(text: String, size: int = 30, color: Color = TEXT, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l


static func wrap_label(text: String, size: int = 28, color: Color = TEXT, width: float = 0.0, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := label(text, size, color, align)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if width > 0.0:
		l.custom_minimum_size.x = width
	return l


static func button(text: String, bg: Color = GOLD, fg: Color = DARK_TEXT, font_size: int = 34, min_height: float = 96.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, min_height)
	b.add_theme_font_size_override("font_size", font_size)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		b.add_theme_color_override(state, fg)
	b.add_theme_color_override("font_disabled_color", Color(fg, 0.4))
	var sb_n := button_sb(bg, bg.lightened(0.25))
	var sb_h := button_sb(bg.lightened(0.08), bg.lightened(0.4))
	var sb_p := button_sb(bg.darkened(0.14), bg.darkened(0.22))
	var sb_d := button_sb(Color(bg, 0.3), Color(1, 1, 1, 0.06))
	b.add_theme_stylebox_override("normal", sb_n)
	b.add_theme_stylebox_override("hover", sb_h)
	b.add_theme_stylebox_override("pressed", sb_p)
	b.add_theme_stylebox_override("disabled", sb_d)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(func(): _play_click())
	return b


static func button_sb(bg: Color, border_color: Color) -> StyleBoxFlat:
	var sb := flat_sb(bg, 30, 3, border_color)
	sb.content_margin_left = 24
	sb.content_margin_right = 24
	sb.content_margin_top = 14
	sb.content_margin_bottom = 16
	sb.shadow_color = Color(0, 0, 0, 0.28)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0, 4)
	return sb


static func vibrate(duration_ms: int = 40) -> void:
	# 仅移动端触发，且受设置「触感反馈」控制；桌面端与 headless 静默跳过
	if not OS.has_feature("mobile"):
		return
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var sm := (loop as SceneTree).root.get_node_or_null("SaveManager")
		if sm != null and not bool(sm.call("get_setting", "vibration", true)):
			return
	Input.vibrate_handheld(duration_ms)


static func _play_click() -> void:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var am := (loop as SceneTree).root.get_node_or_null("AudioManager")
		if am != null:
			am.call("play_sfx", "click")


static func bar(fill_color: Color, height: float = 24.0, bg_color: Color = Color(0, 0, 0, 0.38)) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, height)
	pb.add_theme_stylebox_override("background", flat_sb(bg_color, int(height / 2.0)))
	pb.add_theme_stylebox_override("fill", flat_sb(fill_color, int(height / 2.0)))
	return pb


static func badge(text: String, bg: Color, fg: Color = TEXT, font_size: int = 22, pad_x: int = 14, pad_y: int = 4) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := flat_sb(bg, 999, 0)
	sb.content_margin_left = pad_x
	sb.content_margin_right = pad_x
	sb.content_margin_top = pad_y
	sb.content_margin_bottom = pad_y
	p.add_theme_stylebox_override("panel", sb)
	var l := label(text, font_size, fg, HORIZONTAL_ALIGNMENT_CENTER)
	p.add_child(l)
	return p


static func emblem(emblem_text: String, color: Color, diameter: float = 80.0, font_size: int = 40, fg: Color = TEXT) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := flat_sb(color, int(diameter / 2.0), 3, color.lightened(0.35))
	p.add_theme_stylebox_override("panel", sb)
	p.custom_minimum_size = Vector2(diameter, diameter)
	p.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var l := label(emblem_text, font_size, fg, HORIZONTAL_ALIGNMENT_CENTER)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	p.add_child(l)
	return p


static func hbox(sep: int = 14) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


static func vbox(sep: int = 14) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func gap(height: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func expander() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.size_flags_vertical = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func hline(color: Color = Color(1, 1, 1, 0.12), thickness: float = 2.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(0, thickness)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


# ============================================================
# 背景与安全区
# ============================================================

static func add_background(root: Control) -> void:
	var grad := Gradient.new()
	grad.set_color(0, BG_TOP)
	grad.set_color(1, BG_BOTTOM)
	grad.add_point(0.5, BG_MID)
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.width = 128
	tex.height = 256
	tex.fill_from = Vector2(0.1, 0.0)
	tex.fill_to = Vector2(0.9, 1.0)
	var tr := TextureRect.new()
	tr.texture = tex
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_SCALE
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(tr)
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.move_child(tr, 0)


static func safe_margins() -> Dictionary:
	# 返回逻辑视口坐标系下的安全区内边距（逻辑像素）；仅移动端全屏时生效
	var out := {"left": 0.0, "top": 0.0, "right": 0.0, "bottom": 0.0}
	if OS.get_name() != "Android" and OS.get_name() != "iOS":
		return out
	if DisplayServer.get_name() == "headless":
		return out
	var win_size := DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return out
	var safe := DisplayServer.get_display_safe_area()
	if safe.size.x <= 0 or safe.size.y <= 0:
		return out
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return out
	var vp_size: Vector2 = tree.root.get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		return out
	var sx := vp_size.x / float(win_size.x)
	var sy := vp_size.y / float(win_size.y)
	out.left = max(0.0, float(safe.position.x) * sx)
	out.top = max(0.0, float(safe.position.y) * sy)
	out.right = max(0.0, float(win_size.x - safe.position.x - safe.size.x) * sx)
	out.bottom = max(0.0, float(win_size.y - safe.position.y - safe.size.y) * sy)
	return out


static func wrap_safe(inner: Control) -> MarginContainer:
	var m := MarginContainer.new()
	var sm := safe_margins()
	# 额外留一点呼吸空间
	m.add_theme_constant_override("margin_left", int(sm.left) + 36)
	m.add_theme_constant_override("margin_right", int(max(sm.right, 12.0)) + 36)
	m.add_theme_constant_override("margin_top", int(sm.top) + 28)
	m.add_theme_constant_override("margin_bottom", int(sm.bottom) + 28)
	m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	m.add_child(inner)
	return m


static func setup_screen(screen: Control) -> void:
	# 每个界面在 _ready 中调用：铺满全屏并添加渐变背景
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_background(screen)


# ============================================================
# 数据展示辅助
# ============================================================

static func god_color(god_id: String) -> Color:
	if GOD_COLORS.has(god_id):
		return GOD_COLORS[god_id]
	var god: Dictionary = GameData.get_god(god_id)
	if god.has("color"):
		return Color(str(god.color))
	return BLUE


static func rarity_color(rarity: String) -> Color:
	return RARITY_COLORS.get(rarity, RARITY_COLORS.common)


static func keywords_text(tpl: Dictionary) -> String:
	var parts: Array = []
	for kw in tpl.get("keywords", []):
		if kw == "shield":
			parts.append("护盾 %d" % int(tpl.get("shield", 0)))
		elif KEYWORD_NAMES.has(kw):
			parts.append(KEYWORD_NAMES[kw])
	if not tpl.get("on_death", []).is_empty():
		parts.append("亡语")
	return " · ".join(PackedStringArray(parts))


static func card_keywords_text(card: Dictionary) -> String:
	if card.get("type", "") == "unit":
		return keywords_text(card.unit)
	return ""


static func effect_summary(card: Dictionary) -> String:
	if card.get("type", "") == "unit":
		return "攻 %d   血 %d" % [int(card.unit.atk), int(card.unit.hp)]
	return "法术"


# ============================================================
# 卡牌组件（程序化占位美术：主神配色 + 徽记大字）
# ============================================================

static func card_widget(card: Dictionary, card_size: Vector2, show_desc: bool = true) -> PanelContainer:
	var god_id := str(card.get("god", ""))
	var tint := god_color(god_id)
	var rarity_col := rarity_color(str(card.get("rarity", "common")))
	var w := card_size.x
	var compact := w < 165.0
	var base := Color("#232a55").lerp(tint, 0.22)
	var card_panel := PanelContainer.new()
	card_panel.custom_minimum_size = card_size
	card_panel.clip_contents = true
	var pad_x: int = 8 if compact else 14
	var pad_y: int = 8 if compact else 12
	card_panel.add_theme_stylebox_override("panel", panel_sb(base, 22 if compact else 28, 3 if compact else 4, rarity_col, pad_x, pad_y))

	var v := vbox(4 if compact else 8)
	card_panel.add_child(v)

	# 顶部：费用 + 类型/稀有度
	var top := hbox(6)
	v.add_child(top)
	var cost_d: float = 34.0 if compact else 54.0
	var cost_circle := PanelContainer.new()
	cost_circle.custom_minimum_size = Vector2(cost_d, cost_d)
	cost_circle.add_theme_stylebox_override("panel", flat_sb(GOLD, int(cost_d / 2.0), 2, Color("#fff1b8")))
	var cost_label := label(str(int(card.cost)), 22 if compact else 32, DARK_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cost_circle.add_child(cost_label)
	top.add_child(cost_circle)
	top.add_child(expander())
	var type_text := "单位" if card.type == "unit" else "法术"
	var top_right := vbox(2)
	top_right.alignment = BoxContainer.ALIGNMENT_CENTER
	top_right.add_child(label(type_text, 18 if compact else 24, TEXT, HORIZONTAL_ALIGNMENT_RIGHT))
	if not compact:
		top_right.add_child(label(RARITY_NAMES.get(card.rarity, "普通"), 18, rarity_col, HORIZONTAL_ALIGNMENT_RIGHT))
	top.add_child(top_right)

	# 徽记立绘占位
	var emblem_d: float = 48.0 if compact else min(w * 0.42, 132.0)
	var emblem_font: int = 26 if compact else int(emblem_d * 0.5)
	var em := emblem(str(card.get("emblem", "?")), tint.darkened(0.08), emblem_d, emblem_font)
	v.add_child(em)

	# 名称（紧凑模式字号更小，避免 8 张手牌时撑破宽度）
	var name_size: int = 16 if compact else (30 if w < 240.0 else 34)
	var name_label := label(str(card.name), name_size, TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	v.add_child(name_label)

	# 属性行
	if card.type == "unit":
		var stat_size: int = 17 if compact else 24
		var stats := hbox(4)
		stats.alignment = BoxContainer.ALIGNMENT_CENTER
		stats.add_child(label("攻 %d" % int(card.unit.atk), stat_size, ORANGE))
		stats.add_child(label("·", stat_size, TEXT_DIM))
		stats.add_child(label("血 %d" % int(card.unit.hp), stat_size, GREEN))
		v.add_child(stats)
		var kw_text := keywords_text(card.unit)
		if kw_text != "":
			var kw_size: int = 15 if compact else 21
			var kw_label := label(kw_text, kw_size, GOLD, HORIZONTAL_ALIGNMENT_CENTER)
			kw_label.clip_text = true
			kw_label.autowrap_mode = TextServer.AUTOWRAP_OFF
			v.add_child(kw_label)
	else:
		var sp_size: int = 17 if compact else 24
		v.add_child(label("法术", sp_size, BLUE, HORIZONTAL_ALIGNMENT_CENTER))

	# 描述（非紧凑模式）
	if show_desc and not compact:
		var desc_label := wrap_label(str(card.desc), 21 if w < 260.0 else 24, TEXT_DIM, 0.0, HORIZONTAL_ALIGNMENT_LEFT)
		desc_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		desc_label.clip_text = true
		v.add_child(desc_label)

	# 卡牌内部控件默认不拦截鼠标，由外层决定是否可点击/可拖拽
	ignore_mouse(card_panel)
	return card_panel


## 递归把节点（含自身）的鼠标过滤设为 IGNORE，便于外层统一处理点击/拖拽。
static func ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for ch in node.get_children():
		ignore_mouse(ch)


## 让卡片/面板可点击：先让内部忽略鼠标，再把根节点设为 STOP。
static func clickable(ctrl: Control, on_click: Callable) -> Control:
	ignore_mouse(ctrl)
	ctrl.mouse_filter = Control.MOUSE_FILTER_STOP
	ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	ctrl.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			on_click.call()
	)
	return ctrl


# ============================================================
# 通用弹层：卡组查看 / 选牌
# ============================================================

static func open_deck_popup(parent: Node, deck: Array, relics: Array, title: String, selectable: bool, on_select: Callable = Callable()) -> CanvasLayer:
	var layer := CanvasLayer.new()
	layer.layer = 50
	parent.add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(root)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(dim)

	var content := vbox(16)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 36)
	margin.add_theme_constant_override("margin_top", 80)
	margin.add_theme_constant_override("margin_bottom", 60)
	root.add_child(margin)
	margin.add_child(content)

	var header := hbox(12)
	content.add_child(header)
	header.add_child(label(title, 42, GOLD))
	header.add_child(expander())
	var close_btn := button("关闭" if not selectable else "取消", Color("#465184"), TEXT, 30, 76)
	close_btn.custom_minimum_size = Vector2(170, 76)
	close_btn.pressed.connect(func(): layer.queue_free())
	header.add_child(close_btn)

	if selectable and not relics.is_empty():
		var relic_row := hbox(8)
		content.add_child(relic_row)
		relic_row.add_child(label("遗物：", 24, TEXT_DIM))
		for rid in relics:
			var rd: Dictionary = GameData.get_relic(rid)
			if rd.is_empty():
				continue
			relic_row.add_child(badge("%s %s" % [rd.emblem, rd.name], Color("#3b3f7a"), GOLD, 22))

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content.add_child(scroll)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 20)
	grid.add_theme_constant_override("v_separation", 22)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(grid)

	for i in range(deck.size()):
		var card: Dictionary = GameData.get_card(str(deck[i]))
		var cw := card_widget(card, Vector2(300, 430), true)
		if selectable:
			var idx := i
			clickable(cw, func():
				layer.queue_free()
				if on_select.is_valid():
					on_select.call(idx)
			)
		grid.add_child(cw)

	return layer
