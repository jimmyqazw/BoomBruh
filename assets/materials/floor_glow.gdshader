shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, shadows_disabled, cull_disabled, fog_disabled;
// A soft pool of coloured light on the floor (scripts/components/floor_glow.gd). It lets the floor's own pattern through.

uniform vec3 tint : source_color = vec3(1.0);
uniform float strength : hint_range(0.0, 1.0) = 0.3;
// 0: brightest in the middle, fading all the way out. 1: only a soft ring.
uniform float hollow : hint_range(0.0, 1.0) = 0.5;

void fragment() {
	float far = length(UV);
	float left = clamp(1.0 - far, 0.0, 1.0);
	float pool = left * (0.4 + 0.6 * left);
	float ring = smoothstep(0.35, 0.78, far) * (1.0 - smoothstep(0.78, 1.0, far));
	float glow = (pool * (1.0 - hollow) + ring * hollow) * strength * COLOR.a;
	ALBEDO = tint * glow;
	ALPHA = glow * 0.65;
}
