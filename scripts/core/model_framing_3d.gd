extends RefCounted

enum View { AUTO, FRONT, ANGLED, SIDE, FACE, TORSO }

## Model coordinates, independent of the overlay's window size and Studio's zoom.
## Work in stage space so this also works before a rig enters the scene tree.
static func bounds(meshes: Array[MeshInstance3D], stage: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for mesh in meshes:
		if mesh.mesh == null:
			continue
		var xf := Transform3D.IDENTITY
		var ancestor: Node = mesh
		while ancestor != null and ancestor != stage:
			if ancestor is Node3D:
				xf = ancestor.transform * xf
			ancestor = ancestor.get_parent()
		var part := xf * mesh.get_aabb()
		box = part if first else box.merge(part)
		first = false
	return box

## Fit every corner against the four perspective frustum planes (KEEP_HEIGHT).
## Shift the subject up by half the HUD height, leaving the feet above the bar.
static func fit(box: AABB, canvas: Array, fov: float, humanoid: bool, view := View.AUTO) -> Dictionary:
	var yaw := 0.0
	var pitch := 0.0
	if view == View.SIDE:
		yaw = PI * 0.5
	elif view == View.ANGLED or (view == View.AUTO and not humanoid):
		yaw = deg_to_rad(52.0 if box.size.z > box.size.x else -30.0)
		pitch = deg_to_rad(8.0 if humanoid else 20.0)
	var axes := Basis(Vector3.UP, yaw) * Basis(Vector3.RIGHT, -pitch)
	var center := box.get_center()
	var slope := tan(deg_to_rad(fov * 0.5))
	var aspect := float(canvas[0]) / float(canvas[1])
	var lift := minf(0.25, 44.0 / float(canvas[1]))
	var top := 0.92
	var bottom := top - 2.0 * lift
	var distance := 0.0
	for i in 8:
		var p := axes.transposed() * (box.get_endpoint(i) - center)
		distance = maxf(distance, p.z + absf(p.x) / (0.89 * aspect * slope))
		distance = maxf(distance, (p.y / slope + top * p.z) / (top - lift))
		distance = maxf(distance, (-p.y / slope + bottom * p.z) / (bottom + lift))
		distance = maxf(distance, p.z + 0.06)
	var target := center - axes.y * lift * slope * distance
	var pos := target + axes.z * distance
	return {
		"projection": "perspective", "fov_deg": fov,
		"position": [pos.x, pos.y, pos.z], "target": [target.x, target.y, target.z]
	}
