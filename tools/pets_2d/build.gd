extends SceneTree

## godot --headless --path . --script res://tools/pets_2d/build.gd -- [--output DIR] [--mimi ART_DIR] [--forge COMPILED_DIR] [--pixel-anime COMPILED_DIR]
## Never look for personal files on the host. Only an explicit path includes Mimi.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var output := ProjectSettings.globalize_path("res://examples_packs")
	var source := ""
	var forge := ""
	var pixel_anime := ""
	for i in range(0, args.size(), 2):
		if i+1 >= args.size() or args[i] not in ["--mimi", "--output", "--forge", "--pixel-anime"]:
			printerr("Expected a folder after --output, --mimi, --forge or --pixel-anime.")
			quit(2)
			return
		if args[i] == "--output":
			output = ProjectSettings.globalize_path(args[i+1])
		elif args[i] == "--forge":
			forge = ProjectSettings.globalize_path(args[i+1])
		elif args[i] == "--pixel-anime":
			pixel_anime = ProjectSettings.globalize_path(args[i+1])
		else:
			source = args[i+1]
	if DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Cannot create the package folder.")
		quit(1)
		return
	var only_pixel := not pixel_anime.is_empty() and forge.is_empty() and source.is_empty()
	if not only_pixel:
		var collection := ["brizna","nori","ascua","nacar","cora"]
		if not source.is_empty():
			collection.append("mimi")
		for name in collection:
			var script := load("res://tools/pets_2d/" + name + ".gd") as Script
			if script == null or not script.can_instantiate():
				quit(1)
				return
			var pet = script.new()
			if name == "mimi":
				pet.build(source)
			else:
				pet.build()
			if pet.write(output) != OK:
				quit(1)
				return
	if not forge.is_empty():
		var painter := load("res://tools/pets_2d/painted_cast.gd") as Script
		if painter == null or not painter.can_instantiate():
			quit(1)
			return
		for id in painter.CAST:
			var pet = painter.new()
			pet.build(id,forge)
			if pet.write(output)!=OK:
				quit(1)
				return
	if not pixel_anime.is_empty():
		var pixel_cast := load("res://tools/pets_2d/pixel_anime_cast.gd") as Script
		if pixel_cast == null or not pixel_cast.can_instantiate():
			quit(1)
			return
		for id in pixel_cast.CAST:
			var pet = pixel_cast.new()
			pet.build(id, pixel_anime)
			if pet.write(output) != OK:
				quit(1)
				return
	quit()
