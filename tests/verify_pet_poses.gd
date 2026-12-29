extends "res://tests/verify_pet_reactions.gd"

## Sample the same clip player as the editor in an active, HUD-free overlay.
## Each clip is viewed in isolation. Impulses, physics and combinations are
## assessed separately by --reactive, which plays at the actual event rate.
const PHASES := [.0, .17, .33, .50, .67, .83, .97]

func _exercise() -> void:
	if not app.load_and_activate_pet(current_id) or app.active_pet_id != current_id:
		check(false, "Load pet for pose inspection")
		return
	var rig: PetRigBase = app.rig
	app.behavior.set_process(false)
	await process_frame
	var report := {}
	var edge := []
	var overlap := []
	var empty := []
	var count := 0
	for clip: String in rig.manifest.clips:
		if not rig.has_clip(clip):
			check(false, "Unavailable clip " + clip)
			continue
		rig.reset_to_rest_pose()
		var samples := []
		var duration: float = rig.manifest.clips[clip].duration
		for phase in PHASES:
			rig.scrub_clip_at(clip, duration * phase)
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			var bounds := image.get_used_rect()
			count += 1
			if not bounds.has_area():
				empty.append(clip)
			var cut := bounds.position.x == 0 or bounds.position.y == 0 or \
				bounds.end.x == image.get_width() or bounds.end.y == image.get_height()
			var low: bool = bounds.end.y >= app.hud_panel.position.y
			if cut and clip not in edge:
				edge.append(clip)
			if low and clip not in overlap:
				overlap.append(clip)
			samples.append([phase, bounds.position.x, bounds.position.y, bounds.end.x, bounds.end.y])
			if not capture.is_empty() and (cut or low or phase == .5):
				var name := "%s_%02d.png" % [clip, roundi(phase * 100)]
				image.save_png(capture.path_join(current_id).path_join(name))
		report[clip] = samples
	if not capture.is_empty():
		var path := capture.path_join(current_id).path_join("poses.json")
		PetPackIO.save_bytes(path, JSON.stringify(report).to_utf8_buffer())
	app.behavior.set_process(true)
	check(empty.is_empty(), "All sampled clips have visible art")
	print("POSES ", JSON.stringify({"id":current_id, "clips":report.size(), "samples":count,
		"edge":edge, "below_hud":overlap, "empty":empty}))
