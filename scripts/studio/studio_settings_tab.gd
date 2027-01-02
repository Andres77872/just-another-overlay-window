class_name StudioSettingsTab
extends ScrollContainer

## Settings for Pet Studio and the overlay.
## Houses the explicit Studio MCP activation switch, startup/automation policies,
## live local UNIX socket audit log, manual installation guides for OpenAI Codex
## and Google Antigravity (never modifying external files automatically), and
## general Overlay appearance/privacy controls.

signal feedback_requested(message: String, level: String)
const SCALE_STEPS := [75, 100, 125, 150, 175, 200]
const TypingResponse := preload("res://scripts/core/typing_response.gd")
const TYPING_HELP := [
	"Catalog pets start work after two consecutive keys. This also updates the original timing of older Mimi copies during playback.",
	"Start work on the first key for loops with a consecutive-key rule. Other conditions and manual locks still apply.",
	"Follow each package exactly, including the original five-key threshold on older Mimi copies."
]

var overlay_app: Node = null
var mcp_service: StudioMcpService = null
var _updating_ui := false

# MCP Controls
var mcp_status_badge: Label
var mcp_status_panel: PanelContainer
var mcp_toggle_btn: Button
var chk_persist_startup: CheckBox
var chk_auto_open_studio: CheckBox
var chk_auto_save_overlay: CheckBox
var socket_path_edit: LineEdit
var bridge_path_edit: LineEdit
var requests_count_lbl: Label
var activity_list: ItemList

# Manual Installation Guides
var codex_cmd_edit: CodeEdit
var codex_toml_edit: CodeEdit
var antigravity_json_edit: CodeEdit

# General Overlay Settings
var scale_opt: OptionButton
var chk_show_hud: CheckBox
var chk_audio_enabled: CheckBox
var chk_studio_audio: CheckBox
var audio_vol_slider: HSlider
var audio_vol_lbl: Label
var chk_release_on_type: CheckBox
var chk_ghost_mode: CheckBox
var backend_info_lbl: Label
var _source_label := Label.new()
var _activity_label := Label.new()
var _input_hint := Label.new()
var typing_opt := OptionButton.new()
var _typing_help := Label.new()

func _init() -> void:
	name = "Settings"
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_ui()

func bind_context(app_ref: Node, service_ref: StudioMcpService) -> void:
	overlay_app = app_ref
	if mcp_service != null:
		if mcp_service.status_changed.is_connected(_on_mcp_status_changed):
			mcp_service.status_changed.disconnect(_on_mcp_status_changed)
		if mcp_service.activity_logged.is_connected(_on_mcp_activity_logged):
			mcp_service.activity_logged.disconnect(_on_mcp_activity_logged)

	mcp_service = service_ref
	if mcp_service != null:
		mcp_service.status_changed.connect(_on_mcp_status_changed)
		mcp_service.activity_logged.connect(_on_mcp_activity_logged)

	refresh_all()

func _build_ui() -> void:
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 10)
	add_child(outer)

	# Top Split: Left = MCP Control + General Settings | Right = Manual Installation Guide (Codex & Antigravity)
	var top_split := HSplitContainer.new()
	top_split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_split.split_offset = 610
	outer.add_child(top_split)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 10)
	top_split.add_child(left_col)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 10)
	top_split.add_child(right_col)

	_build_input_card(left_col)
	_build_general_app_settings_card(left_col)
	_build_mcp_activation_card(left_col)
	_build_installation_guides_card(right_col)

func _build_input_card(parent: VBoxContainer) -> void:
	var card := StudioTheme.make_card(parent, "Keyboard activity", StudioTheme.ACCENT_CYAN)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	_source_label.add_theme_font_size_override("font_size", 14)
	_source_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_source_label)
	_activity_label.add_theme_color_override("font_color", StudioTheme.TEXT_PRIMARY)
	_activity_label.add_theme_font_size_override("font_size", 12)
	row.add_child(_activity_label)
	_input_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_input_hint.add_theme_font_size_override("font_size", 12)
	_input_hint.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	card.add_child(_input_hint)
	var response := HBoxContainer.new()
	var label := Label.new()
	label.text = "Start work animation"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	response.add_child(label)
	for caption in ["Automatic", "On first key", "Saved rule"]:
		typing_opt.add_item(caption)
	typing_opt.item_selected.connect(func(index: int) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.behavior.typing_response.mode = TypingResponse.MODES[index]
		_typing_help.text = TYPING_HELP[index]
		overlay_app._save_preferences()
		_emit_fb("Typing response updated for playback. Pet files stay unchanged.", "success")
	)
	response.add_child(typing_opt)
	card.add_child(response)
	_typing_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_typing_help.add_theme_font_size_override("font_size", 12)
	_typing_help.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	card.add_child(_typing_help)

func show_activity(snap: Dictionary) -> void:
	if overlay_app == null or overlay_app.metrics == null:
		return
	var counter: MetricsClient = overlay_app.metrics
	var label := counter.source_name()
	if _source_label.text != label:
		_source_label.text = label
		_source_label.tooltip_text = counter.backend_mode
		var ready := counter.backend_mode in ["xwayland_xi2", "evdev_global"]
		var accent := StudioTheme.ACCENT_EMERALD if ready else StudioTheme.ACCENT_AMBER
		_source_label.add_theme_color_override("font_color", accent)
		_input_hint.text = counter.source_hint() + " Type in another window to check the count. Pet Studio receives totals and key states, never the text."
	_activity_label.text = StudioTheme.count(int(snap.keys_session), "key") + " this session"

func _build_mcp_activation_card(parent: VBoxContainer) -> void:
	var card := StudioTheme.make_card(parent, "MCP server for AI agents", StudioTheme.ACCENT_CYAN)

	var desc := Label.new()
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	desc.text = (
		"Local agents such as OpenAI Codex and Google Antigravity can manage Pet Studio " +
		"to create 2D and 3D pets, draw sprites and sprite strips, animate multiple tracks, configure triggers and hitboxes, and preview poses as PNGs. " +
		"The server uses a private UNIX socket (0600), opens no TCP ports, and supports Undo (Ctrl+Z)."
	)
	card.add_child(desc)

	# Prominent Activation Bar
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	card.add_child(act_row)

	mcp_status_panel = PanelContainer.new()
	mcp_status_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mcp_status_panel.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 7, 1, Vector2(12, 8)))
	act_row.add_child(mcp_status_panel)

	mcp_status_badge = Label.new()
	mcp_status_badge.text = "Off. No sockets are open."
	mcp_status_badge.add_theme_font_size_override("font_size", 12)
	mcp_status_badge.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	mcp_status_panel.add_child(mcp_status_badge)

	mcp_toggle_btn = Button.new()
	mcp_toggle_btn.text = "Enable MCP"
	mcp_toggle_btn.custom_minimum_size = Vector2(210, 36)
	StudioTheme.style_button(mcp_toggle_btn, "primary")
	mcp_toggle_btn.pressed.connect(_on_toggle_mcp_pressed)
	act_row.add_child(mcp_toggle_btn)

	# Policies Checkboxes
	chk_persist_startup = CheckBox.new()
	chk_persist_startup.text = "Automatically start the MCP server when launching the application"
	chk_persist_startup.tooltip_text = "If unchecked (recommended), MCP starts disabled until you enable it here."
	chk_persist_startup.toggled.connect(func(on: bool) -> void:
		if _updating_ui or mcp_service == null:
			return
		mcp_service.persist_on_startup = on
		if overlay_app != null:
			overlay_app._save_preferences()
		_emit_fb("MCP startup preference updated.", "info")
	)
	card.add_child(chk_persist_startup)

	chk_auto_open_studio = CheckBox.new()
	chk_auto_open_studio.text = "Open Pet Studio automatically when an agent begins editing a desktop pet"
	chk_auto_open_studio.toggled.connect(func(on: bool) -> void:
		if _updating_ui or mcp_service == null:
			return
		mcp_service.auto_open_studio = on
		if overlay_app != null:
			overlay_app._save_preferences()
	)
	card.add_child(chk_auto_open_studio)

	chk_auto_save_overlay = CheckBox.new()
	chk_auto_save_overlay.text = "Save and live sync with the desktop pet after every agent edit"
	chk_auto_save_overlay.toggled.connect(func(on: bool) -> void:
		if _updating_ui or mcp_service == null:
			return
		mcp_service.auto_save_overlay = on
		if overlay_app != null:
			overlay_app._save_preferences()
	)
	card.add_child(chk_auto_save_overlay)

	# Local Paths Readout
	var pgrid := GridContainer.new()
	pgrid.columns = 2
	pgrid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pgrid.add_theme_constant_override("h_separation", 8)
	pgrid.add_theme_constant_override("v_separation", 5)
	card.add_child(pgrid)

	var l_sock := Label.new()
	l_sock.text = "UNIX socket (0600):"
	l_sock.add_theme_font_size_override("font_size", 11)
	l_sock.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	pgrid.add_child(l_sock)

	socket_path_edit = LineEdit.new()
	socket_path_edit.editable = false
	socket_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pgrid.add_child(socket_path_edit)

	var l_br := Label.new()
	l_br.text = "Python stdio bridge:"
	l_br.add_theme_font_size_override("font_size", 11)
	l_br.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	pgrid.add_child(l_br)

	bridge_path_edit = LineEdit.new()
	bridge_path_edit.editable = false
	bridge_path_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pgrid.add_child(bridge_path_edit)

	# Live Activity Log
	var log_hdr := HBoxContainer.new()
	log_hdr.add_theme_constant_override("separation", 8)
	card.add_child(log_hdr)

	requests_count_lbl = Label.new()
	requests_count_lbl.text = "MCP activity in this session (0 requests)"
	requests_count_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	requests_count_lbl.add_theme_font_size_override("font_size", 11)
	requests_count_lbl.add_theme_color_override("font_color", StudioTheme.ACCENT_AMBER)
	log_hdr.add_child(requests_count_lbl)

	var btn_exp_dir := Button.new()
	btn_exp_dir.text = "Exports folder"
	StudioTheme.set_icon(btn_exp_dir, "folder")
	btn_exp_dir.pressed.connect(func() -> void:
		var exp_dir: String = McpPathGuard.get_exports_dir_abs()
		if OS.shell_show_in_file_manager(exp_dir, true) != OK:
			OS.shell_open(exp_dir)
		_emit_fb("MCP exports folder: " + exp_dir, "info")
	)
	log_hdr.add_child(btn_exp_dir)

	var btn_clear := Button.new()
	btn_clear.text = "Clear log"
	btn_clear.pressed.connect(func() -> void:
		if mcp_service != null:
			mcp_service.clear_activity_log()
			_refresh_activity_log()
	)
	log_hdr.add_child(btn_clear)

	activity_list = ItemList.new()
	activity_list.custom_minimum_size = Vector2(0, 118)
	card.add_child(activity_list)

func _build_general_app_settings_card(parent: VBoxContainer) -> void:
	var card := StudioTheme.make_card(parent, "Desktop behavior", StudioTheme.ACCENT_EMERALD)

	var row_sc := HBoxContainer.new()
	row_sc.add_theme_constant_override("separation", 10)
	card.add_child(row_sc)

	var lbl_sc := Label.new()
	lbl_sc.text = "Desktop pet scale:"
	row_sc.add_child(lbl_sc)

	scale_opt = OptionButton.new()
	for i in SCALE_STEPS.size():
		scale_opt.add_item("%d%%" % SCALE_STEPS[i], i)
		scale_opt.set_item_metadata(i, SCALE_STEPS[i] / 100.0)
	scale_opt.item_selected.connect(func(idx: int) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.user_scale_mul = float(scale_opt.get_item_metadata(idx))
		overlay_app._apply_user_scale()
		overlay_app._save_preferences()
		overlay_app._update_passthrough_now()
		_emit_fb("Desktop pet scale updated to %d%%." % int(round(overlay_app.user_scale_mul * 100.0)), "success")
	)
	row_sc.add_child(scale_opt)

	chk_show_hud = CheckBox.new()
	chk_show_hud.text = "Show keystrokes, clicks, and KPM below the pet"
	chk_show_hud.toggled.connect(func(on: bool) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.show_hud_pill = on
		overlay_app.hud_panel.visible = on and not overlay_app.x11_bridge.ghost_mode
		overlay_app._save_preferences()
		overlay_app._update_passthrough_now()
	)
	card.add_child(chk_show_hud)

	chk_audio_enabled = CheckBox.new()
	chk_audio_enabled.text = "Enable desktop pet sound (muted by default)"
	chk_audio_enabled.toggled.connect(func(on: bool) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.audio_enabled = on
		overlay_app.apply_audio_preferences()
		overlay_app._save_preferences()
		_emit_fb("Desktop pet sound enabled." if on else "Desktop pet sound muted.", "info")
	)
	card.add_child(chk_audio_enabled)

	chk_studio_audio = CheckBox.new()
	chk_studio_audio.text = "Play sound in Pet Studio preview and audio editor"
	chk_studio_audio.toggled.connect(func(on: bool) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.studio_audio_enabled = on
		overlay_app.apply_audio_preferences()
		overlay_app._save_preferences()
	)
	card.add_child(chk_studio_audio)

	var vol_row := HBoxContainer.new()
	vol_row.add_theme_constant_override("separation", 8)
	card.add_child(vol_row)
	var vol_title := Label.new()
	vol_title.text = "Volume:"
	vol_row.add_child(vol_title)
	audio_vol_slider = StudioTheme.make_slider(0.0, 100.0, 1.0, "Master volume for pet animations and Studio audio preview")
	audio_vol_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	audio_vol_slider.value_changed.connect(func(v: float) -> void:
		if audio_vol_lbl != null:
			audio_vol_lbl.text = "%d%%" % int(round(v))
		if _updating_ui or overlay_app == null:
			return
		overlay_app.audio_volume = clampf(v / 100.0, 0.0, 1.0)
		overlay_app.apply_audio_preferences()
		overlay_app._save_preferences()
	)
	vol_row.add_child(audio_vol_slider)
	audio_vol_lbl = Label.new()
	audio_vol_lbl.text = "80%"
	audio_vol_lbl.custom_minimum_size = Vector2(38, 0)
	audio_vol_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vol_row.add_child(audio_vol_lbl)
	var btn_test_snd := Button.new()
	btn_test_snd.text = "Test"
	StudioTheme.set_icon(btn_test_snd, "audio")
	btn_test_snd.tooltip_text = "Play a short chime at the current volume"
	btn_test_snd.pressed.connect(func() -> void:
		if overlay_app != null and overlay_app.rig != null:
			overlay_app.rig.ensure_audio_controller().play_test_chime()
			_emit_fb("Test sound played at %d%% volume." % int(round(audio_vol_slider.value)), "info")
	)
	vol_row.add_child(btn_test_snd)

	chk_release_on_type = CheckBox.new()
	chk_release_on_type.text = "Resume automatic reactions when I start typing"
	chk_release_on_type.toggled.connect(func(on: bool) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.manual_release_on_type = on
		overlay_app._save_preferences()
	)
	card.add_child(chk_release_on_type)

	chk_ghost_mode = CheckBox.new()
	chk_ghost_mode.text = "Ghost mode: clicks pass through the pet"
	chk_ghost_mode.toggled.connect(func(on: bool) -> void:
		if _updating_ui or overlay_app == null:
			return
		overlay_app.set_ghost_mode(on, false)
	)
	card.add_child(chk_ghost_mode)

	backend_info_lbl = Label.new()
	backend_info_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	backend_info_lbl.add_theme_font_size_override("font_size", 11)
	backend_info_lbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	card.add_child(backend_info_lbl)

	var btns_row := HFlowContainer.new()
	btns_row.add_theme_constant_override("h_separation", 8)
	btns_row.add_theme_constant_override("v_separation", 6)
	card.add_child(btns_row)

	var b_pets := Button.new()
	b_pets.text = "Open pets folder"
	StudioTheme.set_icon(b_pets, "folder")
	b_pets.pressed.connect(func() -> void:
		PetPackIO.open_pets_folder("")
	)
	btns_row.add_child(b_pets)

	var b_rst := Button.new()
	b_rst.text = "Reset session counters"
	StudioTheme.set_icon(b_rst, "refresh")
	b_rst.pressed.connect(func() -> void:
		if overlay_app != null and overlay_app.metrics != null:
			overlay_app.metrics.reset_session_counters()
			_emit_fb("Current session counters have been reset.", "info")
	)
	btns_row.add_child(b_rst)

func _build_installation_guides_card(parent: VBoxContainer) -> void:
	var card := StudioTheme.make_card(parent, "Connect Codex or Antigravity", StudioTheme.ACCENT_AMBER)

	var notice := Label.new()
	notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice.add_theme_font_size_override("font_size", 11)
	notice.add_theme_color_override("font_color", StudioTheme.TEXT_SECONDARY)
	notice.text = (
		"The app leaves ~/.codex and ~/.gemini unchanged. " +
		"Register the bridge once in your client. To grant access, press Enable MCP on this page."
	)
	card.add_child(notice)

	# 1. OpenAI Codex Guide
	var codex_hdr := HBoxContainer.new()
	card.add_child(codex_hdr)
	var clbl := Label.new()
	clbl.text = "1. Codex CLI: run this command"
	clbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clbl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	codex_hdr.add_child(clbl)

	var btn_cp_cmd := Button.new()
	btn_cp_cmd.text = "Copy command"
	StudioTheme.set_icon(btn_cp_cmd, "copy")
	StudioTheme.style_button(btn_cp_cmd, "primary")
	btn_cp_cmd.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(codex_cmd_edit.text.strip_edges())
		_emit_fb("'codex mcp add' command copied to clipboard.", "success")
	)
	codex_hdr.add_child(btn_cp_cmd)

	codex_cmd_edit = CodeEdit.new()
	codex_cmd_edit.editable = false
	codex_cmd_edit.custom_minimum_size = Vector2(0, 44)
	card.add_child(codex_cmd_edit)

	var toml_hdr := HBoxContainer.new()
	card.add_child(toml_hdr)
	var tlbl := Label.new()
	tlbl.text = "Or add this block to ~/.codex/config.toml"
	tlbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tlbl.add_theme_font_size_override("font_size", 11)
	tlbl.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	toml_hdr.add_child(tlbl)

	var btn_cp_toml := Button.new()
	btn_cp_toml.text = "Copy TOML"
	StudioTheme.set_icon(btn_cp_toml, "copy")
	btn_cp_toml.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(codex_toml_edit.text.strip_edges())
		_emit_fb("TOML block for ~/.codex/config.toml copied to clipboard.", "success")
	)
	toml_hdr.add_child(btn_cp_toml)

	codex_toml_edit = CodeEdit.new()
	codex_toml_edit.editable = false
	codex_toml_edit.custom_minimum_size = Vector2(0, 74)
	card.add_child(codex_toml_edit)

	card.add_child(HSeparator.new())

	# 2. Google Antigravity Guide
	var agy_hdr := HBoxContainer.new()
	card.add_child(agy_hdr)
	var albl := Label.new()
	albl.text = "2. Google Antigravity: ~/.gemini/config/mcp_config.json"
	albl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	albl.add_theme_color_override("font_color", StudioTheme.ACCENT_CYAN)
	agy_hdr.add_child(albl)

	var btn_cp_agy := Button.new()
	btn_cp_agy.text = "Copy JSON"
	StudioTheme.set_icon(btn_cp_agy, "copy")
	StudioTheme.style_button(btn_cp_agy, "primary")
	btn_cp_agy.pressed.connect(func() -> void:
		DisplayServer.clipboard_set(antigravity_json_edit.text.strip_edges())
		_emit_fb("Antigravity JSON configuration copied to clipboard.", "success")
	)
	agy_hdr.add_child(btn_cp_agy)

	var agy_steps := Label.new()
	agy_steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	agy_steps.add_theme_font_size_override("font_size", 11)
	agy_steps.add_theme_color_override("font_color", StudioTheme.TEXT_MUTED)
	agy_steps.text = (
		"Edit ~/.gemini/config/mcp_config.json and add the entry 'pet-studio' inside 'mcpServers', " +
		"then open Additional Options (...) > MCP Servers in Antigravity. The bridge needs only the Python 3 standard library."
	)
	card.add_child(agy_steps)

	antigravity_json_edit = CodeEdit.new()
	antigravity_json_edit.editable = false
	antigravity_json_edit.custom_minimum_size = Vector2(0, 152)
	StudioTheme.apply_json_highlighter(antigravity_json_edit)
	card.add_child(antigravity_json_edit)

	var doc_hint := Label.new()
	doc_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	doc_hint.add_theme_font_size_override("font_size", 11)
	doc_hint.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
	doc_hint.text = "See the MCP section of README.md for setup instructions. Only connect clients you trust."
	card.add_child(doc_hint)

func _on_toggle_mcp_pressed() -> void:
	if mcp_service == null:
		return
	var target_state: bool = not mcp_service.enabled
	var res := mcp_service.set_mcp_enabled(target_state, true)
	if not bool(res.get("ok", false)):
		_emit_fb("MCP error: " + str(res.get("error", "")), "error")
	else:
		if mcp_service.enabled:
			_emit_fb("Studio MCP server listening on " + str(res.get("socket_path", "")), "success")
		else:
			_emit_fb("Studio MCP server disabled.", "info")
	refresh_all()

func _on_mcp_status_changed(_is_on: bool, _sock: String) -> void:
	refresh_all()

func _on_mcp_activity_logged(_entry: Dictionary) -> void:
	_refresh_activity_log()

func refresh_all() -> void:
	_updating_ui = true

	var bridge_p := PetPackIO.external_path("res://mcp/pet_studio_mcp.py")
	var sock_p: String = "/run/user/1000/jaow_pet_studio_mcp.sock"

	if mcp_service != null:
		var st := mcp_service.get_status_dict()
		var is_on: bool = bool(st.get("enabled", false)) and bool(st.get("listening", false))
		bridge_p = str(st.get("bridge_script_path", bridge_p))
		sock_p = str(st.get("socket_path", sock_p))

		chk_persist_startup.set_pressed_no_signal(mcp_service.persist_on_startup)
		chk_auto_open_studio.set_pressed_no_signal(mcp_service.auto_open_studio)
		chk_auto_save_overlay.set_pressed_no_signal(mcp_service.auto_save_overlay)

		if is_on:
			mcp_status_badge.text = "On. Listening on a private UNIX socket (0600)."
			mcp_status_badge.add_theme_color_override("font_color", StudioTheme.ACCENT_EMERALD)
			mcp_status_panel.add_theme_stylebox_override("panel", StudioTheme.make_box(Color(0.04, 0.22, 0.16, 0.72), StudioTheme.ACCENT_EMERALD, 7, 1, Vector2(12, 8)))
			mcp_toggle_btn.text = "Disable MCP"
			StudioTheme.style_button(mcp_toggle_btn, "danger")
		else:
			var err_s: String = str(st.get("last_error", ""))
			mcp_status_badge.text = ("Could not start: " + err_s) if not err_s.is_empty() else "Off. No sockets are open."
			mcp_status_badge.add_theme_color_override("font_color", StudioTheme.ACCENT_ROSE if not err_s.is_empty() else StudioTheme.TEXT_MUTED)
			mcp_status_panel.add_theme_stylebox_override("panel", StudioTheme.make_box(StudioTheme.BG_INPUT, StudioTheme.BORDER_SUBTLE, 7, 1, Vector2(12, 8)))
			mcp_toggle_btn.text = "Enable MCP"
			StudioTheme.style_button(mcp_toggle_btn, "primary")

	socket_path_edit.text = sock_p
	bridge_path_edit.text = bridge_p

	# Populate copy-ready Codex & Antigravity snippets with exact resolved path
	codex_cmd_edit.text = "codex mcp add pet-studio -- python3 \"%s\"" % bridge_p
	codex_toml_edit.text = (
		"[mcp_servers.pet-studio]\n" +
		"command = \"python3\"\n" +
		"args = [\"%s\"]"
	) % bridge_p
	antigravity_json_edit.text = JSON.stringify({
		"mcpServers": {
			"pet-studio": {
				"command": "python3",
				"args": [bridge_p]
			}
		}
	}, "  ")

	if overlay_app != null:
		var response := TypingResponse.MODES.find(overlay_app.behavior.typing_response.mode)
		typing_opt.select(response)
		_typing_help.text = TYPING_HELP[response]
		chk_show_hud.set_pressed_no_signal(bool(overlay_app.show_hud_pill))
		chk_audio_enabled.set_pressed_no_signal(bool(overlay_app.audio_enabled))
		chk_studio_audio.set_pressed_no_signal(bool(overlay_app.studio_audio_enabled))
		var vol_pct: float = round(float(overlay_app.audio_volume) * 100.0)
		audio_vol_slider.set_value_no_signal(vol_pct)
		audio_vol_lbl.text = "%d%%" % int(vol_pct)
		chk_release_on_type.set_pressed_no_signal(bool(overlay_app.manual_release_on_type))
		if overlay_app.x11_bridge != null:
			chk_ghost_mode.set_pressed_no_signal(bool(overlay_app.x11_bridge.ghost_mode))

		var best_sc_idx: int = 1
		var best_diff: float = 999.0
		for i in range(scale_opt.item_count):
			var d: float = absf(float(scale_opt.get_item_metadata(i)) - float(overlay_app.user_scale_mul))
			if d < best_diff:
				best_diff = d
				best_sc_idx = i
		scale_opt.select(best_sc_idx)

		if overlay_app.metrics != null:
			show_activity(overlay_app.metrics.get_snapshot())
			backend_info_lbl.text = "Data folder   " + ProjectSettings.globalize_path("user://")

	_refresh_activity_log()
	_updating_ui = false

func _refresh_activity_log() -> void:
	if activity_list == null:
		return
	activity_list.clear()
	if mcp_service == null:
		return
	requests_count_lbl.text = "MCP activity in this session (%d requests)" % mcp_service.total_requests_served
	if mcp_service.activity_log.is_empty():
		activity_list.add_item("No MCP activity recorded yet.")
		return
	for entry in mcp_service.activity_log:
		var ok := bool(entry.get("ok", true))
		var row := activity_list.add_item("%s   %s: %s (%.1f ms)" % [
			str(entry.get("time", "")),
			str(entry.get("method", "")),
			str(entry.get("summary", "")),
			float(entry.get("ms", 0.0))
		], StudioTheme.Icons.get_icon("done" if ok else "error"))
		activity_list.set_item_icon_modulate(row, StudioTheme.ACCENT_EMERALD if ok else StudioTheme.ACCENT_ROSE)

func _emit_fb(msg: String, lvl: String) -> void:
	feedback_requested.emit(msg, lvl)
