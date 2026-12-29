class_name MetricsClient
extends Node

signal key_pressed(keys_held: int, snapshot: Dictionary)
signal key_released(keys_held: int)
signal mouse_clicked(button: String, snapshot: Dictionary)
signal mouse_scrolled(snapshot: Dictionary)
signal counters_updated(snapshot: Dictionary)
signal backend_changed(backend_mode: String)

const SYSTEM_SOCKET_PATH := "/run/just-another-overlay-window/metrics.sock"
const LEGACY_SYSTEM_SOCKET_PATH := "/run/overlay-mascotas/metrics.sock"
const STATS_SAVE_PATH := "user://stats/counters.json"
const FLUSH_INTERVAL_SEC := 30.0
const RETRY_SECONDS := 0.75

var backend_mode := "connecting" # "evdev_global" | "xwayland_xi2" | "offline_local"
var keys_held := 0

var session_counts := {
	"keys": 0,
	"clicks_left": 0,
	"clicks_right": 0,
	"clicks_middle": 0,
	"clicks_extra": 0,
	"scroll": 0
}

var lifetime_counts := {
	"keys": 0,
	"clicks_left": 0,
	"clicks_right": 0,
	"clicks_middle": 0,
	"clicks_extra": 0,
	"scroll": 0
}

var daily_ledger: Dictionary = {} # "YYYY-MM-DD" -> counts dict

var _uds: StreamPeerUDS = StreamPeerUDS.new()
var _connected := false
var _active_socket_path := ""
var _rx_buffer := ""
var _reconnect_timer := 0.0
var _system_upgrade_timer := 0.0
var _flush_timer := 0.0
var _dirty := false
var _spawned_daemon_pid := -1
var auto_connect := true
var _wayland := OS.get_environment("XDG_SESSION_TYPE") == "wayland" or OS.has_environment("WAYLAND_DISPLAY")

func source_name() -> String:
	match backend_mode:
		"evdev_global":
			return "Linux · evdev"
		"xwayland_xi2":
			return "XWayland only" if _wayland else "X11 · XInput2"
		"connecting":
			return "Connecting…"
		"reconnecting":
			return "Reconnecting…"
		_:
			return "No input source"

func source_hint() -> String:
	match backend_mode:
		"evdev_global":
			return "The local input service counts keys across applications, including native Wayland windows."
		"xwayland_xi2":
			if _wayland:
				return "Only XWayland windows reach this counter. For native Wayland apps, see the optional Linux input service in the setup guide."
			return "The desktop counter receives input from X11 windows. Native Wayland windows require the optional Linux input service."
		"connecting", "reconnecting":
			return "Waiting for the local counter. Keyboard reactions resume on connection."
		_:
			return "No keyboard events are arriving. Check the display and the local input service."

func _ready() -> void:
	_load_persisted_stats()
	if auto_connect:
		_attempt_connect(true)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		flush_stats_to_disk()

func get_user_socket_path() -> String:
	var xdg := OS.get_environment("XDG_RUNTIME_DIR")
	if not xdg.is_empty():
		return xdg.path_join("just_another_overlay_window.sock")
	return "/tmp/just_another_overlay_window_%d.sock" % OS.get_process_id()

func get_snapshot() -> Dictionary:
	var today := _today_key()
	var d: Dictionary = daily_ledger.get(today, _zero_dict())
	var clicks_today := int(d.get("clicks_left", 0)) + int(d.get("clicks_right", 0)) + int(d.get("clicks_middle", 0)) + int(d.get("clicks_extra", 0))
	var clicks_total := int(lifetime_counts.get("clicks_left", 0)) + int(lifetime_counts.get("clicks_right", 0)) + int(lifetime_counts.get("clicks_middle", 0)) + int(lifetime_counts.get("clicks_extra", 0))
	var clicks_session := int(session_counts.get("clicks_left", 0)) + int(session_counts.get("clicks_right", 0)) + int(session_counts.get("clicks_middle", 0)) + int(session_counts.get("clicks_extra", 0))
	return {
		"backend": backend_mode,
		"keys_today": int(d.get("keys", 0)),
		"clicks_today": clicks_today,
		"clicks_left_today": int(d.get("clicks_left", 0)),
		"clicks_right_today": int(d.get("clicks_right", 0)),
		"keys_session": int(session_counts["keys"]),
		"clicks_session": clicks_session,
		"keys_lifetime": int(lifetime_counts["keys"]),
		"clicks_lifetime": clicks_total,
		"scroll_today": int(d.get("scroll", 0))
	}

func connect_to_custom_socket(sock_path: String) -> Error:
	_uds.disconnect_from_host()
	_connected = false
	_rx_buffer = ""
	var err: Error = _uds.connect_to_host(sock_path)
	if err == OK:
		_connected = true
		_active_socket_path = sock_path
	return err

func _attempt_connect(allow_spawn: bool) -> void:
	_uds.disconnect_from_host()
	_connected = false
	_rx_buffer = ""

	# 1. Prefer hardened systemd evdev service socket if /run/just-another-overlay-window exists (with legacy fallback)
	if DirAccess.dir_exists_absolute("/run/just-another-overlay-window") and _try_socket(SYSTEM_SOCKET_PATH):
		return
	if DirAccess.dir_exists_absolute("/run/overlay-mascotas") and _try_socket(LEGACY_SYSTEM_SOCKET_PATH):
		return

	# 2. Otherwise connect to user-space daemon socket (auto-spawning if needed)
	var usock := get_user_socket_path()
	if _file_or_socket_dir_has(usock) and _try_socket(usock):
		return

	if allow_spawn:
		_spawn_user_daemon(usock)

func _file_or_socket_dir_has(abs_path: String) -> bool:
	var base := abs_path.get_base_dir()
	var fname := abs_path.get_file()
	var da := DirAccess.open(base)
	if da == null:
		return false
	da.list_dir_begin()
	var item := da.get_next()
	while not item.is_empty():
		if item == fname:
			da.list_dir_end()
			return true
		item = da.get_next()
	da.list_dir_end()
	return false

func _try_socket(path: String) -> bool:
	var peer: StreamPeerUDS = StreamPeerUDS.new()
	if peer.connect_to_host(path) == OK:
		_uds = peer
		_connected = true
		_active_socket_path = path
		_reconnect_timer = 0.0
		return true
	return false

func _spawn_user_daemon(usock: String) -> void:
	var daemon_bin := ProjectSettings.globalize_path("res://bin/overlay_metrics_daemon")
	if not FileAccess.file_exists(daemon_bin):
		var exe_dir := OS.get_executable_path().get_base_dir()
		daemon_bin = exe_dir.path_join("bin/overlay_metrics_daemon")
	if FileAccess.file_exists(daemon_bin):
		_spawned_daemon_pid = OS.create_process(daemon_bin, PackedStringArray(["--socket", usock, "--mode", "0600", "--exit-on-disconnect"]))

func connect_started_helper() -> void:
	# The helper binds asynchronously. Check only the socket of a pending
	# launch. A slow or unavailable service must not block the first frame.
	if auto_connect and not _connected and _spawned_daemon_pid > 0:
		var path := get_user_socket_path()
		if _file_or_socket_dir_has(path) and _try_socket(path):
			_spawned_daemon_pid = -1

func _process(delta: float) -> void:
	if _dirty:
		_flush_timer += delta
		if _flush_timer >= FLUSH_INTERVAL_SEC:
			flush_stats_to_disk()

	if not auto_connect and not _connected:
		return

	if not _connected:
		connect_started_helper()
		if not _connected:
			_reconnect_timer += delta
			if _reconnect_timer >= RETRY_SECONDS:
				_reconnect_timer = 0.0
				_attempt_connect(true)
			return

	# If running on XWayland fallback, periodically check if systemd evdev service came online
	if _active_socket_path != SYSTEM_SOCKET_PATH and _active_socket_path != LEGACY_SYSTEM_SOCKET_PATH and backend_mode != "evdev_global":
		_system_upgrade_timer += delta
		if _system_upgrade_timer >= 4.0:
			_system_upgrade_timer = 0.0
			if DirAccess.dir_exists_absolute("/run/just-another-overlay-window") and _file_or_socket_dir_has(SYSTEM_SOCKET_PATH):
				if _try_socket(SYSTEM_SOCKET_PATH):
					return
			if DirAccess.dir_exists_absolute("/run/overlay-mascotas") and _file_or_socket_dir_has(LEGACY_SYSTEM_SOCKET_PATH):
				if _try_socket(LEGACY_SYSTEM_SOCKET_PATH):
					return

	_uds.poll()
	var st: int = _uds.get_status()
	if st == StreamPeerSocket.STATUS_NONE or st == StreamPeerSocket.STATUS_ERROR:
		_connected = false
		backend_mode = "reconnecting"
		backend_changed.emit(backend_mode)
		return

	var avail: int = _uds.get_available_bytes()
	if avail > 0:
		var chunk_res: Array = _uds.get_partial_data(avail)
		if chunk_res.size() >= 2 and int(chunk_res[0]) == OK:
			var raw_bytes: PackedByteArray = chunk_res[1]
			_rx_buffer += raw_bytes.get_string_from_utf8()
			_consume_lines()

func _consume_lines() -> void:
	var nl := _rx_buffer.find("\n")
	while nl != -1:
		var line := _rx_buffer.substr(0, nl).strip_edges()
		_rx_buffer = _rx_buffer.substr(nl + 1)
		if not line.is_empty():
			_handle_protocol_line(line)
		nl = _rx_buffer.find("\n")

func _handle_protocol_line(line: String) -> void:
	var code := line.substr(0, 1)
	match code:
		"B":
			var bname := line.substr(2).strip_edges()
			if bname != backend_mode:
				backend_mode = bname
				backend_changed.emit(backend_mode)
		"K":
			keys_held = int(line.substr(2).strip_edges())
			_increment_metric("keys")
			var snap := get_snapshot()
			key_pressed.emit(keys_held, snap)
			counters_updated.emit(snap)
		"k":
			keys_held = int(line.substr(2).strip_edges())
			key_released.emit(keys_held)
		"L":
			_increment_metric("clicks_left")
			var snap := get_snapshot()
			mouse_clicked.emit("left", snap)
			counters_updated.emit(snap)
		"R":
			_increment_metric("clicks_right")
			var snap := get_snapshot()
			mouse_clicked.emit("right", snap)
			counters_updated.emit(snap)
		"M":
			_increment_metric("clicks_middle")
			var snap := get_snapshot()
			mouse_clicked.emit("middle", snap)
			counters_updated.emit(snap)
		"E":
			_increment_metric("clicks_extra")
			var snap := get_snapshot()
			mouse_clicked.emit("extra", snap)
			counters_updated.emit(snap)
		"S":
			_increment_metric("scroll")
			var snap := get_snapshot()
			mouse_scrolled.emit(snap)
			counters_updated.emit(snap)

func _increment_metric(field: String) -> void:
	session_counts[field] = int(session_counts.get(field, 0)) + 1
	lifetime_counts[field] = int(lifetime_counts.get(field, 0)) + 1
	var today := _today_key()
	if not daily_ledger.has(today):
		daily_ledger[today] = _zero_dict()
	var d: Dictionary = daily_ledger[today]
	d[field] = int(d.get(field, 0)) + 1
	_dirty = true

func reset_session_counters() -> void:
	session_counts = _zero_dict()
	counters_updated.emit(get_snapshot())

func _today_key() -> String:
	var dt := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [int(dt["year"]), int(dt["month"]), int(dt["day"])]

func _zero_dict() -> Dictionary:
	return {
		"keys": 0,
		"clicks_left": 0,
		"clicks_right": 0,
		"clicks_middle": 0,
		"clicks_extra": 0,
		"scroll": 0
	}

func _load_persisted_stats() -> void:
	if not FileAccess.file_exists(STATS_SAVE_PATH):
		return
	var raw := FileAccess.get_file_as_string(STATS_SAVE_PATH)
	var parsed = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var lt = parsed.get("lifetime", {})
	if lt is Dictionary:
		for k in lifetime_counts.keys():
			lifetime_counts[k] = maxi(0, int(lt.get(k, 0)))
	var dl = parsed.get("daily", {})
	if dl is Dictionary:
		daily_ledger = dl.duplicate(true)

func flush_stats_to_disk() -> void:
	if not _dirty:
		return
	_flush_timer = 0.0
	var dir_path := STATS_SAVE_PATH.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir_path))
	var payload := {
		"version": 1,
		"lifetime": lifetime_counts,
		"daily": daily_ledger
	}
	var tmp_path := STATS_SAVE_PATH + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "  "))
		f.flush()
		f.close()
		DirAccess.rename_absolute(
			ProjectSettings.globalize_path(tmp_path),
			ProjectSettings.globalize_path(STATS_SAVE_PATH)
		)
		_dirty = false
