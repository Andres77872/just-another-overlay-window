extends SceneTree

## ImageGen sheets can be a few pixels off-grid. Repack entire drawings,
## with zero resampling, using the gaps nearest each nominal cut. This stage
## adds transparent gutters before Sprite Forge measures the original poses.
const Grid := preload("res://tools/pets_2d/illustrated_grid.gd")
const CELL := 416

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("Expected an output directory followed by one or more 4 x 4 sheets")
		quit(2)
		return
	var out := args[0]
	if DirAccess.make_dir_recursive_absolute(out) != OK:
		quit(1)
		return
	for input in args.slice(1):
		var drawings := Grid.read(input,4,4)
		if drawings.size() != 16:
			quit(1)
			return
		var atlas := Image.create(CELL*4,CELL*4,false,Image.FORMAT_RGBA8)
		for index in 16:
			var frame := drawings[index]
			var size := frame.get_size()
			if maxi(size.x,size.y)>CELL-40:
				printerr("Unusually large cell %d in %s" % [index,input])
				quit(1)
				return
			var offset := Vector2i(index%4,index/4)*CELL+(Vector2i(CELL,CELL)-size)/2
			atlas.blit_rect(frame,Rect2i(Vector2i.ZERO,size),offset)
		if atlas.save_png(out.path_join(input.get_file())) != OK:
			quit(1)
			return
	quit()
