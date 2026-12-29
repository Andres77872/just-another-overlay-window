extends SceneTree

## Rebuild the generated catalogue without inspecting an installed library.
## godot --headless --script res://tools/pets_2d/build_presets.gd -- OUTPUT_DIR
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=1 or args[0].is_empty():
		printerr("Pass an output directory after --")
		quit(2)
		return
	var directory := ProjectSettings.globalize_path(args[0])
	if DirAccess.make_dir_recursive_absolute(directory)!=OK:
		quit(1)
		return
	var examples := {"mechanical_switch_mk2":"mechanical_switch_mk2.petpack",
		"runic_grimoire":"runic_grimoire.petpack","astro_vrm_3d":"astro_vrm_3d.petpack"}
	for recipe in PetTemplatesAndImporters.Starters.RECIPES:
		var id: String = PetTemplatesAndImporters.Starters.RECIPES[recipe].id
		if PetTemplatesAndImporters.export_starter(recipe, directory) != OK:
			quit(1)
			return
		examples[id] = id + ".petpack"
	var art := preload("res://scripts/presets/pixel_art_pets.gd").new()
	if art.jelly_grid().save_png(directory.path_join("cyber_slime_grid_6x5.png")) != OK:
		quit(1)
		return
	for id in PetPackIO.GENERATED_BUILTIN_IDS:
		var data := BuiltinPetsGenerator.build_preset(id)
		if data.is_empty():
			quit(1)
			return
		examples[id] = PetPackIO.GENERATED_BUILTINS[id].file
		PetTemplatesAndImporters._write_in_memory_pack(directory.path_join(examples[id]),data.manifest,data.assets)
	PetTemplatesAndImporters._generate_external_switch_mk2_pack(directory.path_join(examples.mechanical_switch_mk2))
	PetTemplatesAndImporters._generate_external_grimoire_pack(directory.path_join(examples.runic_grimoire))
	PetTemplatesAndImporters._generate_external_astro_vrm_3d_pack(directory.path_join(examples.astro_vrm_3d))
	for id in examples:
		var read := PetPackIO.read_petpack(directory.path_join(examples[id]),true)
		if not read.ok or read.id!=id:
			printerr("Could not verify ",examples[id]," ",read.get("error",""))
			quit(1)
			return
		print(id," · ",read.clips.size()," clips · ",read.manifest.triggers.size()," rules")
	quit()
