extends RefCounted

## Non-skeletal GLB channels. A rotating screw, a landing light and a rudder
## each have a local rest transform, separately from the whole model.
## Only import can register a node. Manifest keys are opaque lookup IDs.
const RigidClips := preload("res://scripts/presets/rigid_clips_3d.gd")
const Sampler := preload("res://scripts/core/vrm/vrma_sampler.gd")
const PREFIX := "part/"
var ids: Array[String] = [RigidClips.MODEL]
var channels := {} # Animation track path -> editor ID
var _nodes: Dictionary[String, Node3D] = {}
var _rest: Dictionary[Node3D, Transform3D] = {}
var _originals: Dictionary[StringName, Animation] = {}

func cache_timing(state: GLTFState, scene: Node3D) -> void:
	var sources: Array = state.json.get("animations", [])
	if sources.is_empty():
		return
	for player: AnimationPlayer in scene.find_children("*", "AnimationPlayer", true, false):
		var root := player.get_node_or_null(player.root_node)
		if root == null:
			continue
		for id in player.get_animation_list():
			if id == &"RESET":
				continue
			for source in sources:
				if source is Dictionary and (sources.size() == 1 or source.get("name", "") == str(id)):
					_originals[id] = Sampler.recover(state, source, player.get_animation(id), root)
					break

func original(id: StringName, fallback: Animation) -> Animation:
	return _originals.get(id, fallback)

func register(part: Node3D, root: Node3D, path: String, editable: bool) -> void:
	if not _rest.has(part):
		_rest[part] = part.transform
	if not editable or channels.has(path):
		return
	var id := PREFIX + str(root.get_path_to(part))
	_nodes[id] = part
	channels[path] = id
	ids.append(id)

func find(id: String) -> Node3D:
	return _nodes.get(id)

func rotation_at_rest(id: String) -> Quaternion:
	if not _nodes.has(id):
		return Quaternion.IDENTITY
	return _rest[_nodes[id]].basis.get_rotation_quaternion()

func restore() -> void:
	for part in _rest:
		part.transform = _rest[part]

func restore_copy(source: Node3D, destination: Node3D) -> void:
	for part in _rest:
		var other := destination.get_node_or_null(source.get_path_to(part)) as Node3D
		if other != null:
			other.transform = _rest[part]

func append_reset_keys(anim: Animation, stage: Node3D) -> void:
	for part in _rest:
		var path := stage.get_path_to(part)
		var xf := _rest[part]
		var pos := anim.add_track(Animation.TYPE_POSITION_3D)
		anim.track_set_path(pos, path)
		anim.position_track_insert_key(pos, 0.0, xf.origin)
		var rot := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(rot, path)
		anim.rotation_track_insert_key(rot, 0.0, xf.basis.get_rotation_quaternion())
		var size := anim.add_track(Animation.TYPE_SCALE_3D)
		anim.track_set_path(size, path)
		anim.scale_track_insert_key(size, 0.0, xf.basis.get_scale())
