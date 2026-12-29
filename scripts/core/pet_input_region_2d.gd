extends RefCounted

## A single mask serves all the cells in a sprite sheet. Use the same alpha
## threshold when loading a package and when previewing an edited texture.
static func alpha_mask(image: Image) -> BitMap:
	var bitmap := BitMap.new()
	bitmap.create_from_image_alpha(image, 0.14)
	return bitmap

## A window accepts a single polygon. A closed contour can be reached along
## an edge traversed in both directions without adding any area. Union first:
## overlapping body parts must remain clickable under the even-odd fill rule.
static func join(rings: Array[PackedVector2Array]) -> PackedVector2Array:
	var path := PackedVector2Array()
	for ring in rings:
		if ring.size() < 3:
			continue
		var first := path.is_empty()
		path.append_array(ring)
		path.append(ring[0])
		if not first:
			path.append(path[0])
	return path

## Merge in pairs so a large body is not clipped against each detail in turn.
## Keep the final rings separate for the Studio silhouette preview.
static func merge(parts: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	if parts.size() < 2:
		return parts
	while parts.size() > 2:
		var next: Array[PackedVector2Array] = []
		for i in range(0, parts.size() - 1, 2):
			var merged := Geometry2D.merge_polygons(parts[i], parts[i+1])
			if not merged.is_empty():
				next.append(join(merged))
		if parts.size() % 2 == 1:
			next.append(parts[-1])
		parts = next
	if parts.size() < 2:
		return parts
	return Geometry2D.merge_polygons(parts[0], parts[1])
