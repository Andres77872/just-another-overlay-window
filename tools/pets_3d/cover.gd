extends RefCounted

## A straight-alpha thumbnail from a rendered desktop pose.
static func png(image: Image) -> PackedByteArray:
	image = image.get_region(image.get_used_rect())
	var factor := minf(1,300.0/maxi(image.get_width(),image.get_height()))
	image.resize(roundi(image.get_width()*factor),roundi(image.get_height()*factor),Image.INTERPOLATE_LANCZOS)
	# The transparent SubViewport is premultiplied. The PNG in Studio
	# has straight alpha and must look clean on both light and dark cards.
	for y in image.get_height():
		for x in image.get_width():
			var color := image.get_pixel(x,y)
			if color.a>0.0 and color.a<1.0:
				image.set_pixel(x,y,Color(color.r/color.a,color.g/color.a,color.b/color.a,color.a).clamp())
	image.fix_alpha_edges()
	return image.save_png_to_buffer()
