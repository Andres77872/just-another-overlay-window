extends RefCounted

## All hitbox coordinates are local to the rig, or to an optional animated
## pivot (node_id). The editor uses the same shape and transform as input.
static func bounds(zone: Dictionary) -> Rect2:
	if zone.get("shape") == "circle":
		var c: Array = zone.circle
		var r := Vector2.ONE * float(c[2])
		return Rect2(Vector2(c[0],c[1]) - r, r*2)
	var rect: Array = zone.rect
	return Rect2(rect[0],rect[1],rect[2],rect[3])

static func set_bounds(zone: Dictionary, rect: Rect2) -> void:
	if zone.get("shape") == "circle":
		var radius := maxf(4.0, rect.size.x * 0.5)
		zone.circle = [rect.position.x + radius, rect.position.y + radius, radius]
	else:
		zone.rect = [rect.position.x,rect.position.y,rect.size.x,rect.size.y]

static func contains(zone: Dictionary, point: Vector2) -> bool:
	var rect := bounds(zone)
	if zone.get("shape") == "circle":
		return point.distance_squared_to(rect.get_center()) <= rect.size.x * rect.size.x * 0.25
	return rect.has_point(point)

static func outline(zone: Dictionary, xf: Transform2D) -> PackedVector2Array:
	var rect := bounds(zone)
	if zone.get("shape") == "circle":
		var points := PackedVector2Array()
		for i in 40:
			points.append(xf * (rect.get_center() + Vector2.from_angle(i * TAU / 40.0) * rect.size.x * 0.5))
		return points
	return xf * PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])
