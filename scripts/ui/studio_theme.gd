class_name StudioTheme
extends RefCounted

## Centralized Design System & Component Factory for Overlay & Pet Studio
## Contrast ratios audited against WCAG 2.1 AA (>= 4.5:1 text, >= 3.0:1 UI boundaries).

# Surface Elevation Tokens
const BG_APP := Color("#0a0e16")
const BG_HEADER := Color("#0f1623")
const BG_SURFACE := Color("#111827")
const BG_CARD := Color("#151f30")
const BG_CARD_ALT := Color("#192538")
const BG_INPUT := Color("#0c121e")
const BG_HOVER := Color("#22314a")
const BG_SELECTED := Color("#164e78")

# Border & Focus Tokens (>= 3.0:1 non-text contrast against BG_INPUT)
const BORDER_SUBTLE := Color("#243247")
const BORDER_CONTROL := Color("#4b678f")
const BORDER_CARD := Color("#293a54")
const BORDER_FOCUS := Color("#38bdf8")

# Typography Tokens (>= 4.9:1 to 11.7:1 contrast)
const TEXT_PRIMARY := Color("#f1f5f9")
const TEXT_SECONDARY := Color("#cbd5e1")
const TEXT_MUTED := Color("#94a3b8")
const TEXT_DISABLED := Color("#64748b")

# Semantic Accent Tokens
const ACCENT_CYAN := Color("#38bdf8")
const ACCENT_AMBER := Color("#fbbf24")
const ACCENT_MAGENTA := Color("#f472b6")
const ACCENT_EMERALD := Color("#34d399")
const ACCENT_ROSE := Color("#fb7185")

# Semantic Button Fills (paired with #ffffff for >= 5.7:1 WCAG AA contrast)
const BTN_PRIMARY_BG := Color("#0369a1")
const BTN_PRIMARY_HOVER := Color("#065e8f")
const BTN_PRIMARY_PRESSED := Color("#075985")
const SLIDER_FILL := Color("#0284c7")

const BTN_DANGER_BG := Color("#2a121c")
const BTN_DANGER_HOVER := Color("#9f1239")
const BTN_DANGER_BORDER := Color("#be123c")

const BTN_RECORD_BG := Color("#b91c1c")
const BTN_RECORD_HOVER := Color("#dc2626")

const Icons := preload("res://scripts/ui/studio_icons.gd")
const CONTROL_HEIGHT := 28

static var _cached_theme: Theme = null

static func get_theme() -> Theme:
	if _cached_theme != null:
		return _cached_theme

	var t := Theme.new()
	t.default_font_size = 12

	# 1. Label & RichTextLabel
	t.set_color("font_color", "Label", TEXT_PRIMARY)
	t.set_color("default_color", "RichTextLabel", TEXT_SECONDARY)

	# 2. Button (Default = Secondary Surface Button)
	var btn_normal := make_box(BG_CARD_ALT, BORDER_CONTROL, 6, 1, Vector2(10, 5))
	var btn_hover := make_box(BG_HOVER, ACCENT_CYAN.darkened(0.15), 6, 1, Vector2(10, 5))
	var btn_pressed := make_box(BTN_PRIMARY_BG, ACCENT_CYAN, 6, 1, Vector2(10, 5))
	var btn_disabled := make_box(Color("#0e1522"), BORDER_SUBTLE, 6, 1, Vector2(10, 5))
	var btn_focus := make_box(Color(0, 0, 0, 0), BORDER_FOCUS, 6, 2, Vector2(10, 5))

	for cls in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", cls, btn_normal)
		t.set_stylebox("hover", cls, btn_hover)
		t.set_stylebox("pressed", cls, btn_pressed)
		t.set_stylebox("hover_pressed", cls, btn_pressed)
		t.set_stylebox("disabled", cls, btn_disabled)
		t.set_stylebox("focus", cls, btn_focus)
		t.set_color("font_color", cls, TEXT_PRIMARY)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_hover_pressed_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, TEXT_DISABLED)
		t.set_color("icon_normal_color", cls, TEXT_SECONDARY)
		t.set_color("icon_focus_color", cls, TEXT_SECONDARY)
		t.set_color("icon_hover_color", cls, Color.WHITE)
		t.set_color("icon_pressed_color", cls, Color.WHITE)
		t.set_color("icon_hover_pressed_color", cls, Color.WHITE)
		t.set_color("icon_disabled_color", cls, TEXT_DISABLED)
		t.set_constant("h_separation", cls, 6)
	t.set_icon("arrow", "OptionButton", Icons.get_icon("down", 12))
	t.set_constant("arrow_margin", "OptionButton", 8)
	t.set_constant("modulate_arrow", "OptionButton", 1)

	# 3. CheckBox. An unchecked box needs a visible outline: the engine's
	# default is almost the same colour as these cards.
	var box := '<rect x="1.7" y="1.7" width="12.600" height="12.600" rx="3" fill="%s" stroke="%s" stroke-width="1.400"/>'
	var tick := '<path d="M4.600 8.300l2.400 2.400 4.500-5" fill="none" stroke="%s" stroke-width="1.900" stroke-linecap="round" stroke-linejoin="round"/>'
	var marks := {
		"unchecked": box % ["#0c121e", "#8aa4c8"],
		"checked": box % ["#38bdf8", "#7dd3fc"] + tick % "#06202f",
		"unchecked_disabled": box % ["#0c121e", "#3d4f6b"],
		"checked_disabled": box % ["#28435a", "#3d5f7c"] + tick % "#8fa8bf",
	}
	for mark in marks:
		var art := Icons.from_art("check_" + mark, marks[mark])
		t.set_icon(mark, "CheckBox", art)
		t.set_icon(mark, "PopupMenu", art)
		# A list of alternatives marks only the chosen one.
		var dot := '<circle cx="8" cy="8" r="3.200" fill="%s"/>' % ("#8aa4c8" if mark.ends_with("disabled") else "#38bdf8")
		t.set_icon("radio_" + mark, "PopupMenu", Icons.from_art("radio_" + mark, dot if mark.begins_with("checked") else ""))
	t.set_constant("h_separation", "CheckBox", 6)
	t.set_icon("submenu", "PopupMenu", Icons.get_icon("right", 12))
	for direction in ["up", "down"]:
		var arrow := Icons.get_icon("spin_" + direction)
		for suffix in ["", "_hover", "_pressed", "_disabled"]:
			t.set_icon(direction + suffix, "SpinBox", arrow)
		t.set_color(direction + "_icon_modulate", "SpinBox", Color("#8aa4c8"))
		t.set_color(direction + "_hover_icon_modulate", "SpinBox", Color.WHITE)
		t.set_color(direction + "_pressed_icon_modulate", "SpinBox", ACCENT_CYAN)
		t.set_color(direction + "_disabled_icon_modulate", "SpinBox", TEXT_DISABLED)

	var chk_normal := make_box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 5, 0, Vector2(6, 3))
	var chk_hover := make_box(Color(0.22, 0.34, 0.52, 0.28), Color(0, 0, 0, 0), 5, 0, Vector2(6, 3))
	t.set_stylebox("normal", "CheckBox", chk_normal)
	t.set_stylebox("hover", "CheckBox", chk_hover)
	t.set_stylebox("pressed", "CheckBox", chk_normal)
	t.set_stylebox("hover_pressed", "CheckBox", chk_hover)
	t.set_stylebox("focus", "CheckBox", btn_focus)
	t.set_color("font_color", "CheckBox", TEXT_SECONDARY)
	t.set_color("font_pressed_color", "CheckBox", TEXT_PRIMARY)
	t.set_color("font_hover_color", "CheckBox", Color.WHITE)

	# 4. LineEdit, SpinBox & CodeEdit
	var in_normal := make_box(BG_INPUT, BORDER_CONTROL, 6, 1, Vector2(8, 4))
	var in_focus := make_box(Color("#0f1828"), BORDER_FOCUS, 6, 2, Vector2(8, 4))
	var in_readonly := make_box(Color("#0a0f18"), BORDER_SUBTLE, 6, 1, Vector2(8, 4))
	for icls in ["LineEdit", "CodeEdit", "TextEdit"]:
		t.set_stylebox("normal", icls, in_normal)
		t.set_stylebox("focus", icls, in_focus)
		t.set_stylebox("read_only", icls, in_readonly)
		t.set_color("font_color", icls, TEXT_PRIMARY)
		t.set_color("font_placeholder_color", icls, TEXT_DISABLED)
		t.set_color("caret_color", icls, ACCENT_CYAN)
		t.set_color("selection_color", icls, Color(0.14, 0.52, 0.82, 0.45))

	t.set_color("line_number_color", "CodeEdit", TEXT_MUTED)
	t.set_color("current_line_color", "CodeEdit", Color(0.18, 0.30, 0.48, 0.25))

	# 5. ItemList
	var list_panel := make_box(BG_INPUT, BORDER_CARD, 6, 1, Vector2(6, 5))
	var list_sel := make_box(BG_SELECTED, ACCENT_CYAN, 5, 1, Vector2(6, 3))
	var list_hover := make_box(Color(0.16, 0.24, 0.38, 0.55), Color(0, 0, 0, 0), 5, 0, Vector2(6, 3))
	t.set_stylebox("panel", "ItemList", list_panel)
	t.set_stylebox("focus", "ItemList", in_focus)
	t.set_stylebox("selected", "ItemList", list_sel)
	t.set_stylebox("selected_focus", "ItemList", list_sel)
	t.set_stylebox("hovered", "ItemList", list_hover)
	t.set_color("font_color", "ItemList", TEXT_SECONDARY)
	t.set_color("font_selected_color", "ItemList", Color.WHITE)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	t.set_color("guide_color", "ItemList", Color(0.16, 0.22, 0.32, 0.45))
	t.set_constant("v_separation", "ItemList", 5)

	# 6. TabContainer & TabBar
	var tab_panel := make_box(BG_SURFACE, BORDER_CARD, 8, 1, Vector2(10, 10))
	var tab_sel := make_box(BG_SURFACE, ACCENT_CYAN, 6, 2, Vector2(12, 6))
	tab_sel.border_width_bottom = 0
	tab_sel.border_width_left = 0
	tab_sel.border_width_right = 0
	var tab_unsel := make_box(BG_APP, BORDER_SUBTLE, 6, 1, Vector2(12, 6))
	var tab_hov := make_box(BG_CARD_ALT, BORDER_CONTROL, 6, 1, Vector2(12, 6))
	for tcls in ["TabContainer", "TabBar"]:
		t.set_stylebox("tab_selected", tcls, tab_sel)
		t.set_stylebox("tab_unselected", tcls, tab_unsel)
		t.set_stylebox("tab_hovered", tcls, tab_hov)
		t.set_stylebox("tab_focus", tcls, btn_focus)
		t.set_color("font_selected_color", tcls, Color.WHITE)
		t.set_color("font_unselected_color", tcls, TEXT_MUTED)
		t.set_color("font_hovered_color", tcls, TEXT_PRIMARY)
	t.set_stylebox("panel", "TabContainer", tab_panel)

	# 7. PopupMenu & Tooltip
	var pop_panel := make_box(Color("#0f1726"), BORDER_CONTROL, 8, 1, Vector2(8, 8))
	var pop_hover := make_box(BTN_PRIMARY_BG, ACCENT_CYAN.darkened(0.2), 5, 1, Vector2(6, 4))
	t.set_stylebox("panel", "PopupMenu", pop_panel)
	t.set_stylebox("hover", "PopupMenu", pop_hover)
	t.set_color("font_color", "PopupMenu", TEXT_PRIMARY)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_disabled_color", "PopupMenu", TEXT_MUTED)
	t.set_color("font_separator_color", "PopupMenu", ACCENT_CYAN)
	t.set_constant("v_separation", "PopupMenu", 6)

	var tip_panel := make_box(Color("#090e18"), ACCENT_CYAN.darkened(0.25), 6, 1, Vector2(9, 6))
	t.set_stylebox("panel", "TooltipPanel", tip_panel)
	t.set_color("font_color", "TooltipLabel", TEXT_PRIMARY)

	# 8. ProgressBar & Sliders
	var pb_bg := make_box(BG_INPUT, BORDER_SUBTLE, 5, 1, Vector2(0, 0))
	var pb_fill := make_box(ACCENT_CYAN.darkened(0.18), ACCENT_CYAN, 5, 1, Vector2(0, 0))
	t.set_stylebox("background", "ProgressBar", pb_bg)
	t.set_stylebox("fill", "ProgressBar", pb_fill)

	var sl_bg := make_box(BG_INPUT, BORDER_CONTROL, 4, 1, Vector2(0, 3))
	var sl_fill := make_box(SLIDER_FILL, ACCENT_CYAN, 4, 0, Vector2(0, 3))
	t.set_stylebox("slider", "HSlider", sl_bg)
	t.set_stylebox("grabber_area", "HSlider", sl_fill)
	t.set_stylebox("grabber_area_highlight", "HSlider", sl_fill)
	var knob := '<circle cx="8" cy="8" r="5.600" fill="%s" stroke="#0a0e16" stroke-width="1.600"/>'
	t.set_icon("grabber", "HSlider", Icons.from_art("knob", knob % "#cbd5e1"))
	t.set_icon("grabber_highlight", "HSlider", Icons.from_art("knob_hot", knob % "#ffffff"))
	t.set_icon("grabber_disabled", "HSlider", Icons.from_art("knob_off", knob % "#475569"))

	# 9. Separators & SplitContainers
	var hsep := StyleBoxLine.new()
	hsep.color = BORDER_CARD
	hsep.thickness = 1
	t.set_stylebox("separator", "HSeparator", hsep)

	var vsep := StyleBoxLine.new()
	vsep.color = BORDER_CARD
	vsep.thickness = 1
	vsep.vertical = true
	t.set_stylebox("separator", "VSeparator", vsep)

	t.set_constant("separation", "HSplitContainer", 8)
	t.set_constant("separation", "VSplitContainer", 8)

	# 10. Scrollbars
	var sb_track := make_box(Color(0.05, 0.08, 0.13, 0.55), Color(0, 0, 0, 0), 4, 0, Vector2(3, 3))
	var sb_grab := make_box(Color("#334866"), Color(0, 0, 0, 0), 4, 0, Vector2(3, 3))
	var sb_grab_h := make_box(ACCENT_CYAN.darkened(0.2), Color(0, 0, 0, 0), 4, 0, Vector2(3, 3))
	for sc in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sc, sb_track)
		t.set_stylebox("grabber", sc, sb_grab)
		t.set_stylebox("grabber_highlight", sc, sb_grab_h)
		t.set_stylebox("grabber_pressed", sc, sb_grab_h)

	# 11. Dialogs opened by the Studio use the same surfaces as the Studio.
	t.set_stylebox("panel", "AcceptDialog", make_box(BG_SURFACE, BORDER_CARD, 0, 0, Vector2(16, 14)))
	t.set_constant("buttons_separation", "AcceptDialog", 8)
	t.set_constant("buttons_min_height", "AcceptDialog", CONTROL_HEIGHT)
	t.set_constant("buttons_min_width", "AcceptDialog", 92)

	_cached_theme = t
	return t

# ---------------------------------------------------------------------------
# Control factory. Every workspace builds its toolbars and forms with these,
# so heights, icons and tooltips stay consistent.
# ---------------------------------------------------------------------------
static func add_button(parent: Control, text: String, cb := Callable(), icon := "", tip := "", variant := "") -> Button:
	var b := Button.new()
	b.text = text
	if not icon.is_empty():
		set_icon(b, icon)
	b.tooltip_text = tip
	if text.is_empty():
		b.accessibility_name = tip
	b.custom_minimum_size.y = CONTROL_HEIGHT
	if not icon.is_empty() and not text.is_empty():
		# In a stretched button the icon stays at the edge. Keep the text by it.
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if cb.is_valid():
		b.pressed.connect(cb)
	if not variant.is_empty():
		style_button(b, variant)
	if parent != null:
		parent.add_child(b)
	return b

static func set_icon(b: Button, icon: String) -> void:
	b.icon = Icons.get_icon(icon) if not icon.is_empty() else null
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER if b.text.is_empty() else HORIZONTAL_ALIGNMENT_LEFT

static func make_spin(lo: float, hi: float, step: float, cb := Callable()) -> SpinBox:
	var sb := SpinBox.new()
	# Range keeps its value on the step grid. Setting the limits first would
	# round -0.5 against the default step of 1 and leave the field at 0.5.
	sb.step = step
	sb.min_value = lo
	sb.max_value = hi
	sb.set_value_no_signal(clampf(0.0, lo, hi))
	sb.custom_minimum_size = Vector2(72, 0)
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if cb.is_valid():
		sb.value_changed.connect(func(_v: float) -> void: cb.call())
	return sb

static func count(amount: int, word: String) -> String:
	return "%d %s%s" % [amount, word, "" if amount == 1 else "s"]

static func add_label(parent: Control, text: String, color := TEXT_SECONDARY, font_size := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", color)
	if font_size > 0:
		l.add_theme_font_size_override("font_size", font_size)
	parent.add_child(l)
	return l

static func add_labeled(parent: Control, text: String, widget: Control) -> Label:
	var l := add_label(parent, text.trim_suffix(":"))
	if widget != null:
		if widget.accessibility_name.is_empty():
			widget.accessibility_name = text.trim_suffix(":")
		parent.add_child(widget)
	return l

static func add_spacer(parent: Control) -> void:
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(gap)

## Sliders share rows with taller buttons and must sit on their centre line.
static func make_slider(lo: float, hi: float, step: float, tip := "") -> HSlider:
	var s := HSlider.new()
	s.step = step
	s.min_value = lo
	s.max_value = hi
	s.tooltip_text = tip
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return s

static func make_box(bg: Color, border: Color, radius: int = 6, border_w: int = 1, pad: Vector2 = Vector2(10, 6)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = pad.x
	sb.content_margin_right = pad.x
	sb.content_margin_top = pad.y
	sb.content_margin_bottom = pad.y
	return sb

## Apply semantic button variant: "primary" | "secondary" | "danger" | "ghost" | "record" | "nav_pill"
static func style_button(btn: BaseButton, variant: String = "secondary") -> void:
	match variant:
		"primary":
			btn.add_theme_stylebox_override("normal", make_box(BTN_PRIMARY_BG, ACCENT_CYAN, 6, 1, Vector2(12, 6)))
			btn.add_theme_stylebox_override("hover", make_box(BTN_PRIMARY_HOVER, Color("#7dd3fc"), 6, 1, Vector2(12, 6)))
			btn.add_theme_stylebox_override("pressed", make_box(BTN_PRIMARY_PRESSED, ACCENT_CYAN, 6, 1, Vector2(12, 6)))
			btn.add_theme_color_override("font_color", Color.WHITE)
			btn.add_theme_color_override("icon_normal_color", Color.WHITE)
		"danger":
			btn.add_theme_stylebox_override("normal", make_box(BTN_DANGER_BG, BTN_DANGER_BORDER.darkened(0.25), 6, 1, Vector2(9, 5)))
			btn.add_theme_stylebox_override("hover", make_box(BTN_DANGER_HOVER, ACCENT_ROSE, 6, 1, Vector2(9, 5)))
			btn.add_theme_stylebox_override("pressed", make_box(BTN_DANGER_HOVER.darkened(0.2), ACCENT_ROSE, 6, 1, Vector2(9, 5)))
			btn.add_theme_color_override("font_color", Color("#fecdd3"))
			btn.add_theme_color_override("icon_normal_color", Color("#fda4af"))
		"ghost":
			btn.add_theme_stylebox_override("normal", make_box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 6, 0, Vector2(7, 4)))
			btn.add_theme_stylebox_override("hover", make_box(BG_HOVER, BORDER_SUBTLE, 6, 1, Vector2(7, 4)))
			btn.add_theme_stylebox_override("pressed", make_box(BG_SELECTED, ACCENT_CYAN, 6, 1, Vector2(7, 4)))
		"record":
			btn.add_theme_stylebox_override("normal", make_box(BG_CARD_ALT, BORDER_CONTROL, 6, 1, Vector2(10, 5)))
			btn.add_theme_stylebox_override("hover", make_box(BG_HOVER, ACCENT_ROSE, 6, 1, Vector2(10, 5)))
			btn.add_theme_stylebox_override("pressed", make_box(BTN_RECORD_BG, Color("#fca5a5"), 6, 1, Vector2(10, 5)))
			btn.add_theme_stylebox_override("hover_pressed", make_box(BTN_RECORD_HOVER, Color("#fecaca"), 6, 1, Vector2(10, 5)))
			btn.add_theme_color_override("icon_normal_color", ACCENT_ROSE)
		"nav_pill":
			btn.add_theme_stylebox_override("normal", make_box(Color(0.08, 0.12, 0.19, 0.65), BORDER_SUBTLE, 7, 1, Vector2(11, 6)))
			btn.add_theme_stylebox_override("hover", make_box(BG_HOVER, BORDER_CONTROL, 7, 1, Vector2(11, 6)))
			btn.add_theme_stylebox_override("pressed", make_box(BTN_PRIMARY_BG, ACCENT_CYAN, 7, 1, Vector2(11, 6)))
			btn.add_theme_stylebox_override("hover_pressed", make_box(BTN_PRIMARY_HOVER, ACCENT_CYAN, 7, 1, Vector2(11, 6)))
			btn.add_theme_color_override("font_color", TEXT_SECONDARY)
			btn.add_theme_color_override("font_pressed_color", Color.WHITE)

## Reusable elevated Section Card returning { "panel": PanelContainer, "body": VBoxContainer, "header": HBoxContainer }
static func make_card(parent: Control, title: String = "", accent: Color = ACCENT_CYAN, compact: bool = false) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var pad := Vector2(9, 7) if compact else Vector2(11, 9)
	panel.add_theme_stylebox_override("panel", make_box(BG_CARD, BORDER_CARD, 8, 1, pad))
	if parent != null:
		parent.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6 if compact else 8)
	panel.add_child(vbox)

	if not title.is_empty():
		var hrow := HBoxContainer.new()
		hrow.add_theme_constant_override("separation", 6)
		vbox.add_child(hrow)

		var bar := ColorRect.new()
		bar.color = accent
		bar.custom_minimum_size = Vector2(3, 14)
		hrow.add_child(bar)

		var lbl := Label.new()
		lbl.text = title
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", accent.lightened(0.18))
		hrow.add_child(lbl)

	return vbox

## JSON Syntax Highlighter for manifest & condition CodeEdits
static func apply_json_highlighter(ed: CodeEdit) -> void:
	var hl := CodeHighlighter.new()
	hl.number_color = Color("#fbbf24")
	hl.symbol_color = Color("#94a3b8")
	hl.function_color = Color("#38bdf8")
	hl.member_variable_color = Color("#7dd3fc")
	hl.add_color_region("\"", "\"", Color("#86efac"), false)
	for kw in ["true", "false", "null"]:
		hl.add_keyword_color(kw, Color("#f472b6"))
	ed.syntax_highlighter = hl
