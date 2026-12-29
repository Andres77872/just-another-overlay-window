class_name StudioEngineVisualizer
extends PanelContainer

var rig: CharacterRigRuntime
var behavior: BehaviorEngine

var _ch0_lbl: Label
var _ch0_bar: ProgressBar
var _cha_lbl: Label
var _cha_bar: ProgressBar
var _chb_lbl: Label
var _chb_bar: ProgressBar
var _kpm_lbl: Label
var _kpm_bar: ProgressBar
var _springs_lbl: Label
var _events_lbl: Label

var _event_log: Array[String] = []

func _init() -> void:
	add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_CARD, StudioTheme.BORDER_CARD, 7, 1, Vector2(9, 6)))

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	add_child(vbox)

	var hrow := HBoxContainer.new()
	hrow.add_theme_constant_override("separation", 8)
	vbox.add_child(hrow)

	var hdr := Label.new()
	hdr.text = "Monitor en Vivo (3 Canales + Resortes)"
	hdr.add_theme_font_size_override("font_size", 11)
	hdr.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	hrow.add_child(hdr)

	_springs_lbl = Label.new()
	_springs_lbl.text = "Resortes: reposo"
	_springs_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_springs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_springs_lbl.clip_text = true
	_springs_lbl.add_theme_font_size_override("font_size", 10)
	_springs_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	hrow.add_child(_springs_lbl)

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 3)
	vbox.add_child(grid)

	_ch0_lbl = _make_small_lbl("Postura: —")
	_ch0_bar = _make_bar()
	grid.add_child(_ch0_lbl)
	grid.add_child(_ch0_bar)

	_kpm_lbl = _make_small_lbl("0 KPM · Idle 0s")
	_kpm_bar = _make_bar()
	grid.add_child(_kpm_lbl)
	grid.add_child(_kpm_bar)

	_cha_lbl = _make_small_lbl("Acción A: —")
	_cha_bar = _make_bar()
	grid.add_child(_cha_lbl)
	grid.add_child(_cha_bar)

	_chb_lbl = _make_small_lbl("Acción B: —")
	_chb_bar = _make_bar()
	grid.add_child(_chb_lbl)
	grid.add_child(_chb_bar)

	_events_lbl = Label.new()
	_events_lbl.text = "Eventos: esperando estímulos..."
	_events_lbl.clip_text = true
	_events_lbl.add_theme_font_size_override("font_size", 10)
	_events_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	vbox.add_child(_events_lbl)

func bind_engine(target_rig: CharacterRigRuntime, target_behavior: BehaviorEngine) -> void:
	rig = target_rig
	behavior = target_behavior
	if behavior != null:
		behavior.action_triggered.connect(func(cname: String, reason: String) -> void:
			_push_log("⚡ %s → %s" % [reason, cname])
		)
		behavior.state_changed.connect(func(st: String, cname: String) -> void:
			_push_log("🔄 %s → %s" % [st, cname])
		)

func _push_log(entry: String) -> void:
	_event_log.push_front(entry)
	if _event_log.size() > 3:
		_event_log.resize(3)
	if _events_lbl != null:
		_events_lbl.text = "Eventos: " + "  ·  ".join(PackedStringArray(_event_log))

func _process(_delta: float) -> void:
	if rig == null or behavior == null or not is_visible_in_tree():
		return

	_update_player_row("Postura", rig.posture_player, _ch0_lbl, _ch0_bar)
	_update_player_row("Acción A", rig.action_player_a, _cha_lbl, _cha_bar)
	_update_player_row("Acción B", rig.action_player_b, _chb_lbl, _chb_bar)

	_kpm_lbl.text = "%d KPM · C:%d · %.0fs%s" % [
		int(round(behavior.current_kpm)),
		behavior.typing_combo,
		behavior.idle_seconds,
		(" · 🎯" + behavior.hovered_hitbox_id) if not behavior.hovered_hitbox_id.is_empty() else ""
	]
	_kpm_bar.value = clampf((behavior.current_kpm / 340.0) * 100.0, 0.0, 100.0)

	var active_springs: Array[String] = []
	for nid in rig.node_entries.keys():
		var sp: SpringDamper2D = rig.node_entries[nid]["spring"]
		var energy := sp.pos_offset.length() + sp.scale_offset.length() * 35.0 + absf(sp.rot_offset_deg) * 0.4
		if energy > 0.35:
			active_springs.append("%s:%.1f" % [str(nid), energy])
	if active_springs.is_empty():
		_springs_lbl.text = "Resortes 2D: reposo"
	else:
		_springs_lbl.text = "Resortes: " + " · ".join(PackedStringArray(active_springs))

func _update_player_row(prefix: String, pl: AnimationPlayer, lbl: Label, bar: ProgressBar) -> void:
	if pl != null and pl.is_playing() and not pl.current_animation.is_empty():
		var pos := pl.current_animation_position
		var dur := maxf(0.01, pl.current_animation_length)
		lbl.text = "%s: %s" % [prefix, pl.current_animation]
		bar.value = clampf((pos / dur) * 100.0, 0.0, 100.0)
	else:
		lbl.text = "%s: —" % prefix
		bar.value = 0.0

func _make_small_lbl(txt: String) -> Label:
	var l := Label.new()
	l.text = txt
	l.clip_text = true
	l.custom_minimum_size = Vector2(138, 0)
	l.add_theme_font_size_override("font_size", 10)
	l.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	return l

func _make_bar() -> ProgressBar:
	var pb := ProgressBar.new()
	pb.min_value = 0.0
	pb.max_value = 100.0
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(64, 8)
	pb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return pb
