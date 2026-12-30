extends RefCounted

## Window size, panel positions and the last folder used. Editor state only:
## nothing here belongs to a pet.
const FILE := "user://studio_window.json"
const SPLITS := ["2d", "3d"]

var _data := {}

func _init() -> void:
	if FileAccess.file_exists(FILE):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(FILE))
		if saved is Dictionary:
			_data = saved

func _pair(value: Variant) -> Variant:
	if value is Array and value.size() == 2 and (value[0] is float or value[0] is int) and (value[1] is float or value[1] is int):
		return Vector2i(int(value[0]), int(value[1]))
	return null

func restore_window(studio: Window) -> void:
	var saved = _pair(_data.get("size"))
	if saved != null:
		studio.size = saved.clamp(studio.min_size, Vector2i(7680, 4320))

func restore_layout(studio: Window) -> void:
	for kind in SPLITS:
		var saved = _pair(_data.get("split_" + kind))
		if saved != null:
			studio._split_offsets[kind == "3d"] = saved
	var now: Vector2i = studio._split_offsets[studio._split_3d]
	studio._stage_split.split_offset = now.x
	studio._rig_split.split_offset = now.y
	if _data.get("timeline") is float:
		studio._timeline_split.split_offset = int(_data.timeline)

func store(studio: Window) -> void:
	studio._split_offsets[studio._split_3d] = Vector2i(studio._stage_split.split_offset, studio._rig_split.split_offset)
	_data.size = [studio.size.x, studio.size.y]
	for kind in SPLITS:
		var at: Vector2i = studio._split_offsets[kind == "3d"]
		_data["split_" + kind] = [at.x, at.y]
	_data.timeline = studio._timeline_split.split_offset
	_write()

func folder(kind: String) -> String:
	var path := str(_data.get("folder_" + kind, ""))
	return path if DirAccess.dir_exists_absolute(path) else ""

func remember_folder(kind: String, path: String) -> void:
	if _data.get("folder_" + kind) != path:
		_data["folder_" + kind] = path
		_write()

func _write() -> void:
	if PetPackIO.save_bytes(ProjectSettings.globalize_path(FILE), JSON.stringify(_data, "  ").to_utf8_buffer()) != OK:
		push_warning("Could not save the Studio window layout.")
