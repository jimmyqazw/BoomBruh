shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// The fireball: a lumpy, churning ball, white-hot at the heart and orange to dark red at the rim.
// `heat` 1 is the fresh blast, 0 burnt out; `ice` turns it to a cold blue burst.
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

instance uniform float heat = 1.0;
instance uniform float seed = 0.0;
instance uniform float ice = 0.0;

varying vec3 at;

void vertex() {
	at = VERTEX;
	float lump = blast_fbm(VERTEX * 2.2 + vec3(seed, seed * 1.7, TIME * 1.3));
	VERTEX *= 0.75 + 0.5 * lump;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float churn = blast_fbm(at * 3.1 + vec3(seed * 0.7, -TIME * 2.4, seed));
	float body = pow(facing, 1.2) * (0.55 + 0.9 * churn);
	float t = clamp(body * (0.2 + heat * 0.85), 0.0, 1.0);
	vec3 cool = vec3(0.45, 0.06, 0.02);
	vec3 mid = vec3(1.0, 0.42, 0.08);
	vec3 hot = vec3(1.0, 0.92, 0.7);
	vec3 color = mix(cool, mid, smoothstep(0.08, 0.5, t));
	color = mix(color, hot, smoothstep(0.7, 1.0, t));
	color = mix(color, vec3(0.45, 0.65, 1.0) * (0.4 + t), ice);
	ALBEDO = color * (0.55 + 0.75 * heat);
	ALPHA = clamp(body * (0.35 + heat) * smoothstep(0.0, 0.25, facing), 0.0, 1.0);
}
