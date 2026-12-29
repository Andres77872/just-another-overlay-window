extends RefCounted

## Pending cells live only in this Studio window. Two variants can point at
## the same physical cell, so the key uses its rectangle, not the step number.
var _pending := {}

func get_cell(pet: String, file: String, rect: Rect2i) -> Image:
	return _pending.get(pet, {}).get(file, {}).get(rect)

func set_cell(pet: String, file: String, rect: Rect2i, image: Image) -> void:
	if image == null:
		_forget(pet, file, rect)
		return
	if not _pending.has(pet):
		_pending[pet] = {}
	if not _pending[pet].has(file):
		_pending[pet][file] = {}
	_pending[pet][file][rect] = image

func _forget(pet: String, file: String, rect: Rect2i) -> void:
	if not _pending.has(pet) or not _pending[pet].has(file):
		return
	_pending[pet][file].erase(rect)
	if _pending[pet][file].is_empty():
		_pending[pet].erase(file)
	if _pending[pet].is_empty():
		_pending.erase(pet)

func count(pet: String) -> int:
	var total := 0
	for file in _pending.get(pet, {}).values():
		total += file.size()
	return total

func pets() -> Array:
	return _pending.keys()

func discard_pet(pet: String) -> void:
	_pending.erase(pet)

## Re-encode only once per sheet. A failed write keeps its edits pending.
func save(pet: String, textures: Dictionary, only_file := "", only_rect := Rect2i()) -> String:
	if PetPackIO.is_builtin_pet(pet):
		return PetPackIO.BUILTIN_READ_ONLY
	for file in _pending.get(pet, {}).keys():
		if not only_file.is_empty() and only_file != file:
			continue
		var texture: Texture2D = textures.get(file)
		if texture == null:
			return "Missing page with pending changes (%s)." % file
		var cells: Dictionary = _pending[pet][file]
		var rects: Array = cells.keys() if only_file.is_empty() else [only_rect]
		if not cells.has(rects[0]):
			continue
		var sheet := texture.get_image()
		sheet.convert(Image.FORMAT_RGBA8)
		var bounds := Rect2i(Vector2i.ZERO, sheet.get_size())
		for rect in rects:
			if not bounds.encloses(rect):
				return "Dimensions of %s have changed. Check the grid." % file
			sheet.blit_rect(cells[rect], Rect2i(Vector2i.ZERO, rect.size), rect.position)
		var path := PetPackIO.get_pet_dir(pet).path_join(file)
		var bytes := sheet.save_webp_to_buffer(false) if path.get_extension().to_lower() == "webp" else sheet.save_png_to_buffer()
		if bytes.is_empty() or PetPackIO.save_bytes(path, bytes) != OK:
			return "Could not save page %s." % file
		textures[file] = ImageTexture.create_from_image(sheet)
		for rect in rects:
			_forget(pet, file, rect)
	return ""
