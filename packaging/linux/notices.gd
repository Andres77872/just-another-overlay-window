extends SceneTree

# Ask the same engine that exports the app for its bundled notices.
func _initialize() -> void:
	var folder := OS.get_cmdline_user_args()[0]
	var license := FileAccess.open(folder.path_join("Godot-LICENSE.txt"), FileAccess.WRITE)
	var credits := FileAccess.open(folder.path_join("Godot-COPYRIGHT.txt"), FileAccess.WRITE)
	if not license or not credits:
		quit(1)
		return
	license.store_line(Engine.get_license_text())
	for component in Engine.get_copyright_info():
		credits.store_line(component.name)
		for part in component.parts:
			credits.store_line("Files: " + ", ".join(part.files))
			credits.store_line("Copyright: " + "\n".join(part.copyright))
			credits.store_line("License: " + part.license + "\n")
	var licenses := Engine.get_license_info()
	for name in licenses:
		credits.store_line(name + "\n" + licenses[name] + "\n")
	quit()
