shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_disabled;

uniform sampler2D albedo_tex : source_color, hint_default_white;
uniform vec4 base_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform vec4 shade_color : source_color = vec4(0.70, 0.66, 0.80, 1.0);
uniform float toony_factor : hint_range(0.0, 1.0) = 0.88;
uniform float shade_shift : hint_range(-1.0, 1.0) = -0.05;
uniform vec4 rim_color : source_color = vec4(0.32, 0.62, 0.90, 1.0);
uniform float rim_mix : hint_range(0.0, 1.0) = 0.24;
uniform float rim_power : hint_range(0.5, 12.0) = 3.2;
uniform vec4 emission_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float kpm_glow : hint_range(0.0, 2.0) = 0.0;
uniform float use_alpha_cutout : hint_range(0.0, 1.0) = 0.0;
uniform bool double_sided = false;
uniform float alpha_cutout_threshold : hint_range(0.01, 0.99) = 0.5;

void fragment() {
	// OPAQUE and MASK must write depth. Even assigning 1.0 to ALPHA disables it.
	if (!FRONT_FACING && !double_sided) {
		discard;
	}
	vec4 tex = texture(albedo_tex, UV) * base_color;
	if (use_alpha_cutout > 0.5 && tex.a < alpha_cutout_threshold) {
		discard;
	}
	ALBEDO = tex.rgb;

	float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim = pow(1.0 - ndv, rim_power) * rim_mix;
	EMISSION = emission_color.rgb + rim_color.rgb * rim + tex.rgb * (kpm_glow * 0.28);
}

void light() {
	float ndl = dot(NORMAL, LIGHT) + shade_shift;
	float edge = mix(0.45, 0.02, toony_factor);
	float lit = smoothstep(-edge, edge, ndl);
	vec3 shaded_albedo = mix(ALBEDO * shade_color.rgb, ALBEDO, lit);
	DIFFUSE_LIGHT += shaded_albedo * LIGHT_COLOR * ATTENUATION / PI;
}
