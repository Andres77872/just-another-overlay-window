shader_type spatial;
render_mode cull_front, unshaded;

uniform vec4 outline_color : source_color = vec4(0.08, 0.10, 0.17, 1.0);
uniform float outline_width : hint_range(0.0, 0.05) = 0.0035;
uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform float cutoff = 0.0;

void vertex() {
	VERTEX += NORMAL * outline_width;
}

void fragment() {
	if (texture(albedo_tex, UV).a < cutoff) {
		discard;
	}
	ALBEDO = outline_color.rgb;
}
