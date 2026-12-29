extends RefCounted

## The grid only needs the cover and a few display fields. Loading it must
## never decode every large atlas or VRM. A card is never proof that a pack
## is installable. Selected entries go through the full package inspector.
var cards := {}
var _installed := {}

func clear() -> void:
	cards.clear()
	_installed.clear()

func _icon(img: Image, side: int) -> Texture2D:
	if img==null or img.is_empty() or maxi(img.get_width(),img.get_height())>PetSchema.MAX_IMAGE_DIMENSION:
		return null
	var box := img.get_used_rect()
	if not box.has_area():
		return null
	var crop := img.get_region(box)
	var factor := float(side)/maxi(box.size.x,box.size.y)
	var size := Vector2i(maxi(1,roundi(box.size.x*factor)),maxi(1,roundi(box.size.y*factor)))
	crop.convert(Image.FORMAT_RGBA8)
	crop.fix_alpha_edges()
	crop.resize(size.x,size.y,Image.INTERPOLATE_LANCZOS if factor<1.0 else Image.INTERPOLATE_NEAREST)
	var icon := Image.create(side,side,false,Image.FORMAT_RGBA8)
	icon.blit_rect(crop,Rect2i(Vector2i.ZERO,size),(Vector2i(side,side)-size)/2)
	return ImageTexture.create_from_image(icon)

func library_icon(id: String) -> Texture2D:
	var path := PetPackIO.get_pet_dir(id).path_join("preview.png")
	if not FileAccess.file_exists(path):
		return null
	var stamp := FileAccess.get_modified_time(path)
	if not _installed.has(path) or _installed[path].stamp!=stamp:
		_installed[path] = {"stamp":stamp,"icon":_icon(PetPackIO._load_safe_image(path),48)}
	return _installed[path].icon

func _card(path: String) -> Dictionary:
	var card := {"name":path.get_file().get_basename(),"description":"Inspect this package for details",
		"rig_mode":"","pieces":0,"grid":false,"search":path.get_file().to_lower(),"level":0,"preview":null}
	var zip := ZIPReader.new()
	if zip.open(path)!=OK:
		return card
	if not zip.file_exists("manifest.json"):
		zip.close()
		return card
	var text := zip.read_file("manifest.json")
	var thumbnail := zip.read_file("preview.png") if zip.file_exists("preview.png") else PackedByteArray()
	zip.close()
	var doc := JSON.new()
	if doc.parse(text.get_string_from_utf8())!=OK or not doc.data is Dictionary:
		return card
	var data: Dictionary = doc.data
	card.name = str(data.get("name",card.name)).left(80)
	card.description = str(data.get("description","")).left(400)
	card.rig_mode = "3d" if data.get("rig_mode")=="3d" else "2d"
	card.level = clampi(int(str(data.get("level",0))),0,99)
	card.pieces = data.nodes.size() if data.get("nodes") is Array else 0
	if data.get("grid_spec") is Dictionary:
		card.grid = data.grid_spec.get("sheets") is Array and not data.grid_spec.sheets.is_empty()
	card.search = ("%s %s %s %s"%[card.search,card.name,card.description,data.get("author","")]).to_lower()
	var cover := Image.new()
	if not thumbnail.is_empty() and cover.load_png_from_buffer(thumbnail)==OK:
		card.preview = _icon(cover,206)
	return card

func scan(folder: String) -> void:
	var present := {}
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".petpack"):
			continue
		var path := folder.path_join(file)
		var timestamp := FileAccess.get_modified_time(path)
		if not cards.has(path) or cards[path].stamp!=timestamp:
			cards[path] = {"stamp":timestamp,"card":_card(path)}
		present[path] = cards[path]
	cards = present

func matches(card: Dictionary, query: String, mode: int) -> bool:
	if mode==1 and card.rig_mode!="2d" or mode==2 and card.rig_mode!="3d":
		return false
	if mode==3 and (card.rig_mode!="2d" or card.pieces!=1):
		return false
	if mode==4 and not card.grid:
		return false
	for word in query.to_lower().split(" ",false):
		if word not in card.search:
			return false
	return true

func inspect(path: String) -> Dictionary:
	if not cards.has(path):
		return PetPackIO.read_petpack(path)
	var entry: Dictionary = cards[path]
	if entry.stamp!=FileAccess.get_modified_time(path):
		return PetPackIO.read_petpack(path)
	if not entry.has("report"):
		entry.report = PetPackIO.read_petpack(path)
	return entry.report
