extends AcceptDialog

const SECTIONS := {
	"Everywhere": [
		["Ctrl+S", "Save and update the desktop pet"],
		["Ctrl+Z  ·  Ctrl+Y", "Undo and redo"],
		["Ctrl+1 … Ctrl+7", "Switch workspace"],
		["F1", "This list"],
	],
	"Animation": [
		["Space", "Play or pause the clip"],
		["Left  ·  Right", "Previous and next keyframe"],
		["Home", "Start of the clip"],
		["K", "Record a keyframe"],
		["Delete", "Delete the keyframe at the playhead"],
		["Ctrl+C  ·  Ctrl+V", "Copy and paste a pose"],
	],
	"2D stage": [
		["G  R  S  P", "Move, rotate, scale, pivot"],
		["H", "Edit zones"],
		["Shift + drag", "Scale both axes together"],
		["Esc", "Cancel the drag in progress"],
		["Wheel  ·  middle drag", "Zoom and pan"],
		["Double-click a zone", "Test its reaction"],
	],
	"3D stage": [
		["R  G  I", "Rotate, move, hands"],
		["X  Y  Z", "Limit to one axis"],
		["F", "Frame the selection"],
		["V", "Larger stage"],
		[",  ·  .", "Step one frame"],
	],
	"Pixel": [
		["B  E  G  I", "Pencil, eraser, fill, dropper"],
		["[  ·  ]", "Brush size"],
		["Arrows", "Nudge the drawing 1 px"],
		["Shift + click", "Line from the last point"],
		["Right-click", "Pick a color"],
		[",  ·  .", "Previous and next frame"],
		["+  ·  -  ·  0", "Zoom in, zoom out, fit"],
		["Wheel  ·  middle drag", "Zoom and pan"],
	],
	"JSON": [
		["Ctrl+Enter", "Apply to the pet"],
	],
}

func _init() -> void:
	title = "Keyboard shortcuts"
	ok_button_text = "Close"
	exclusive = false
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 28)
	add_child(columns)
	var column: VBoxContainer
	for name in SECTIONS:
		if column == null or name in ["2D stage", "Pixel"]:
			column = VBoxContainer.new()
			column.add_theme_constant_override("separation", 6)
			columns.add_child(column)
		StudioTheme.add_label(column, name, StudioTheme.ACCENT_CYAN)
		var grid := GridContainer.new()
		grid.columns = 2
		grid.add_theme_constant_override("h_separation", 16)
		grid.add_theme_constant_override("v_separation", 4)
		column.add_child(grid)
		for row in SECTIONS[name]:
			StudioTheme.add_label(grid, row[0], StudioTheme.TEXT_PRIMARY, 11).custom_minimum_size.x = 122
			StudioTheme.add_label(grid, row[1], StudioTheme.TEXT_SECONDARY, 11)
		var gap := Control.new()
		gap.custom_minimum_size.y = 6
		column.add_child(gap)
	visibility_changed.connect(func() -> void:
		if not visible:
			queue_free()
	)
