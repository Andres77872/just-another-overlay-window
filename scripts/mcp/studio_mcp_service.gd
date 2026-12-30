class_name StudioMcpService
extends Node

## Local On-Demand UNIX Domain Socket MCP Command Bus (UDSServer + StreamPeerUDS).
## Disabled by default (OFF). Activated and configured exclusively from the in-app
## Settings workspace. The server opens no TCP or UDP ports.

signal status_changed(is_enabled: bool, socket_path: String)
signal activity_logged(entry: Dictionary)

const SOCKET_FILENAME := "jaow_pet_studio_mcp.sock"
const MAX_FRAME_BYTES := 8 * 1024 * 1024
const MAX_LOG_ENTRIES := 40
const FPS_LEASE_DURATION_SEC := 3.0

var overlay_app: Node = null
var controller: StudioSessionController = null

# User-configurable settings (managed in Settings)
var enabled := false
var persist_on_startup := false
var auto_open_studio := true
var auto_save_overlay := true

var _server: UDSServer = UDSServer.new()
var _active_socket_path := ""
var _last_error := ""
var _clients: Array[Dictionary] = [] # { peer: StreamPeerUDS, rx: String }
var _rpc_queue: Array[Dictionary] = [] # { peer: StreamPeerUDS, req: Dictionary }
var _processing_rpc := false

var total_requests_served := 0
var activity_log: Array[Dictionary] = []
var _fps_lease_remaining := 0.0

func setup(app_ref: Node, initial_prefs: Dictionary = {}) -> void:
	overlay_app = app_ref
	controller = StudioSessionController.new()
	controller.name = "StudioSessionController"
	add_child(controller)
	controller.setup(overlay_app, self)

	persist_on_startup = bool(initial_prefs.get("enabled_on_startup", false))
	auto_open_studio = bool(initial_prefs.get("auto_open_studio", true))
	auto_save_overlay = bool(initial_prefs.get("auto_save_overlay", true))

	if persist_on_startup:
		set_mcp_enabled(true, false)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_PREDELETE:
		_stop_uds_server()

func _exit_tree() -> void:
	_stop_uds_server()

func get_preferred_socket_path() -> String:
	var custom_env: String = OS.get_environment("PET_STUDIO_MCP_SOCKET").strip_edges()
	if not custom_env.is_empty():
		return custom_env
	var xdg: String = OS.get_environment("XDG_RUNTIME_DIR").strip_edges()
	if not xdg.is_empty() and DirAccess.dir_exists_absolute(xdg):
		return xdg.path_join(SOCKET_FILENAME)
	return "/tmp/%s" % SOCKET_FILENAME

func get_bridge_script_abs_path() -> String:
	return ProjectSettings.globalize_path("res://mcp/pet_studio_mcp.py")

func to_prefs_dict() -> Dictionary:
	return {
		"enabled_on_startup": persist_on_startup,
		"auto_open_studio": auto_open_studio,
		"auto_save_overlay": auto_save_overlay
	}

func get_status_dict() -> Dictionary:
	return {
		"enabled": enabled,
		"listening": _server.is_listening(),
		"socket_path": _active_socket_path if enabled else get_preferred_socket_path(),
		"bridge_script_path": get_bridge_script_abs_path(),
		"connected_clients": _clients.size(),
		"total_requests_served": total_requests_served,
		"persist_on_startup": persist_on_startup,
		"auto_open_studio": auto_open_studio,
		"auto_save_overlay": auto_save_overlay,
		"last_error": _last_error
	}

func is_fps_lease_active() -> bool:
	return enabled and (_fps_lease_remaining > 0.0 or _processing_rpc or not _clients.is_empty())

func set_mcp_enabled(turn_on: bool, save_prefs: bool = true) -> Dictionary:
	_last_error = ""
	if turn_on:
		if enabled and _server.is_listening():
			return {"ok": true, "enabled": true, "socket_path": _active_socket_path}
		var res := _start_uds_server(get_preferred_socket_path())
		if not bool(res.get("ok", false)):
			enabled = false
			_last_error = str(res.get("error", "Error starting UDSServer."))
			status_changed.emit(false, "")
			return res
		enabled = true
		_push_activity("system", "Local MCP server activated on " + _active_socket_path, true, 0.0)
	else:
		var prev_sock: String = _active_socket_path
		_stop_uds_server()
		enabled = false
		if not prev_sock.is_empty():
			_push_activity("system", "Local MCP server deactivated (socket closed).", true, 0.0)

	if save_prefs and overlay_app != null and overlay_app.has_method("_save_preferences"):
		overlay_app._save_preferences()

	status_changed.emit(enabled, _active_socket_path)
	return {"ok": true, "enabled": enabled, "socket_path": _active_socket_path}

func clear_activity_log() -> void:
	activity_log.clear()
	activity_logged.emit({})

func _start_uds_server(sock_path: String) -> Dictionary:
	_stop_uds_server()
	var base_dir: String = sock_path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(base_dir)

	# Detect live instance vs stale socket file
	if _socket_entry_exists(sock_path):
		var probe := StreamPeerUDS.new()
		if probe.connect_to_host(sock_path) == OK:
			probe.disconnect_from_host()
			return {
				"ok": false,
				"error": "Another instance of the app already has MCP socket active on: " + sock_path
			}
		DirAccess.remove_absolute(sock_path)

	var err: Error = _server.listen(sock_path)
	if err != OK:
		return {"ok": false, "error": "UDSServer.listen failed (code %d) in %s" % [err, sock_path]}

	# Owner only (0600). A direct call leaves no visible gap: starting chmod as
	# a program kept the new socket at 0775 for a few milliseconds.
	if FileAccess.set_unix_permissions(sock_path, FileAccess.UNIX_READ_OWNER | FileAccess.UNIX_WRITE_OWNER) != OK:
		_server.stop()
		DirAccess.remove_absolute(sock_path)
		return {"ok": false, "error": "Could not make the MCP socket private: " + sock_path}
	_active_socket_path = sock_path
	return {"ok": true, "socket_path": sock_path}

func _stop_uds_server() -> void:
	for c in _clients:
		var peer: StreamPeerUDS = c["peer"]
		if peer != null:
			peer.disconnect_from_host()
	_clients.clear()
	_rpc_queue.clear()
	if _server.is_listening():
		_server.stop()
	if not _active_socket_path.is_empty() and _socket_entry_exists(_active_socket_path):
		DirAccess.remove_absolute(_active_socket_path)
	_active_socket_path = ""

func _socket_entry_exists(abs_path: String) -> bool:
	var da := DirAccess.open(abs_path.get_base_dir())
	if da == null:
		return false
	var target_name: String = abs_path.get_file()
	da.list_dir_begin()
	var item: String = da.get_next()
	while not item.is_empty():
		if item == target_name:
			da.list_dir_end()
			return true
		item = da.get_next()
	da.list_dir_end()
	return false

func _process(delta: float) -> void:
	if _fps_lease_remaining > 0.0:
		_fps_lease_remaining = maxf(0.0, _fps_lease_remaining - delta)
		if _fps_lease_remaining <= 0.0 and overlay_app != null and overlay_app.behavior != null:
			var keep_60: bool = (overlay_app.studio_window != null and is_instance_valid(overlay_app.studio_window))
			Engine.max_fps = 60 if keep_60 else overlay_app.behavior._current_target_fps

	if not enabled or not _server.is_listening():
		return

	while _server.is_connection_available():
		var peer: StreamPeerUDS = _server.take_connection()
		if peer != null:
			_clients.append({"peer": peer, "rx": ""})
			_bump_fps_lease()

	for i in range(_clients.size() - 1, -1, -1):
		var entry: Dictionary = _clients[i]
		var peer: StreamPeerUDS = entry["peer"]
		peer.poll()
		var st: int = peer.get_status()
		if st == StreamPeerSocket.STATUS_NONE or st == StreamPeerSocket.STATUS_ERROR:
			_clients.remove_at(i)
			continue

		var avail: int = peer.get_available_bytes()
		if avail > 0:
			_bump_fps_lease()
			var chunk_res: Array = peer.get_partial_data(avail)
			if chunk_res.size() >= 2 and int(chunk_res[0]) == OK:
				var raw_bytes: PackedByteArray = chunk_res[1]
				var buf_str: String = str(entry["rx"]) + raw_bytes.get_string_from_utf8()
				if buf_str.length() > MAX_FRAME_BYTES:
					peer.disconnect_from_host()
					_clients.remove_at(i)
					_push_activity("security", "Connection closed: message exceeded 8 MB limit.", false, 0.0)
					continue
				entry["rx"] = _extract_and_enqueue_lines(peer, buf_str)

	if not _processing_rpc and not _rpc_queue.is_empty():
		_drain_rpc_queue_async()

func _bump_fps_lease() -> void:
	_fps_lease_remaining = FPS_LEASE_DURATION_SEC
	if Engine.max_fps < 60:
		Engine.max_fps = 60

func _extract_and_enqueue_lines(peer: StreamPeerUDS, buffer: String) -> String:
	var rem: String = buffer
	var nl: int = rem.find("\n")
	while nl != -1:
		var line: String = rem.substr(0, nl).strip_edges()
		rem = rem.substr(nl + 1)
		if not line.is_empty():
			var parsed: Variant = JSON.parse_string(line)
			if parsed is Dictionary:
				_rpc_queue.append({"peer": peer, "req": parsed})
			else:
				_send_json_line(peer, {
					"jsonrpc": "2.0",
					"id": null,
					"error": {"code": -32700, "message": "Invalid JSON in UDS frame."}
				})
		nl = rem.find("\n")
	return rem

func _drain_rpc_queue_async() -> void:
	_processing_rpc = true
	while not _rpc_queue.is_empty() and enabled:
		var item: Dictionary = _rpc_queue.pop_front()
		var peer: StreamPeerUDS = item["peer"]
		var req: Dictionary = item["req"]
		var req_id: Variant = req.get("id", null)
		var method: String = str(req.get("method", ""))
		var params: Dictionary = req.get("params", {}) if (req.get("params") is Dictionary) else {}

		var t0: int = Time.get_ticks_usec()
		var res: Dictionary = await controller.execute_command(method, params)
		var elapsed_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
		total_requests_served += 1

		var ok_flag: bool = bool(res.get("ok", true))
		var summary: String = str(res.get("error", "OK")) if not ok_flag else _summarize_result(method, params, res)
		_push_activity(method, summary, ok_flag, elapsed_ms)

		if req_id != null:
			_send_json_line(peer, {
				"jsonrpc": "2.0",
				"id": req_id,
				"result": res
			})
	_processing_rpc = false

func _send_json_line(peer: StreamPeerUDS, payload: Dictionary) -> void:
	if peer == null:
		return
	peer.poll()
	if peer.get_status() == StreamPeerSocket.STATUS_CONNECTED:
		var line_bytes: PackedByteArray = (JSON.stringify(payload) + "\n").to_utf8_buffer()
		peer.put_data(line_bytes)

func _summarize_result(method: String, params: Dictionary, res: Dictionary) -> String:
	if res.has("pet_id"):
		return "pet=%s" % str(res["pet_id"])
	if params.has("action"):
		return "action=%s" % str(params["action"])
	if method == "studio.get_state":
		return "State query"
	return "completed"

func _push_activity(method: String, summary: String, ok_flag: bool, elapsed_ms: float) -> void:
	var tdict := Time.get_time_dict_from_system()
	var ts := "%02d:%02d:%02d" % [int(tdict["hour"]), int(tdict["minute"]), int(tdict["second"])]
	var entry := {
		"time": ts,
		"method": method,
		"summary": summary,
		"ok": ok_flag,
		"ms": snappedf(elapsed_ms, 0.1)
	}
	activity_log.push_front(entry)
	if activity_log.size() > MAX_LOG_ENTRIES:
		activity_log.resize(MAX_LOG_ENTRIES)
	activity_logged.emit(entry)
