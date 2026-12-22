shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// The blast's heat wave (the original's 'distortion' effect): bends what is behind the rim of a
// fast-growing ball. `strength` fades it out.
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;
instance uniform float strength = 0.0;

void fragment() {
	float rim = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float ring = smoothstep(0.35, 0.8, rim) * (1.0 - smoothstep(0.85, 1.0, rim));
	vec2 bend = NORMAL.xy * ring * strength * 0.05;
	ALBEDO = textureLod(screen, SCREEN_UV - bend, 0.0).rgb;
	ALPHA = ring * clamp(strength * 4.0, 0.0, 1.0);
}
