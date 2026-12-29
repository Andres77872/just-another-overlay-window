extends "res://scripts/presets/pet_builder_2d.gd"

## Offline export checks every track and atlas before writing.
func write(folder: String) -> Error:
	if not failure.is_empty():
		push_error(failure)
		return ERR_INVALID_DATA
	var dimensions := {}
	for rel in images:
		dimensions[rel] = images[rel].get_size()
	var problem := PetPackIO.ManifestAudit.check(manifest, dimensions)
	if not problem.is_empty():
		push_error(file_name + " · " + problem)
		return ERR_INVALID_DATA
	files["manifest.json"] = JSON.stringify(manifest, "  ").to_utf8_buffer()
	files["preview.png"] = thumbnail().save_png_to_buffer()
	var result := PetPackIO.write_pack(folder.path_join(file_name), files)
	print("%s · %d pieces, %d clips, %d rules, %d zones · %s" % [file_name, parts.size(), manifest.clips.size(), manifest.triggers.size(), manifest.hitboxes.size(), error_string(result)])
	return result
