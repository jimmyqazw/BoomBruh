shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled, fog_disabled;
// The blast's core (the original explosion node): a camera-facing ball with a fiery, streaky
// texture, drawn additively. `tint` is the original colour × fade, already scaled up (HDR).
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

instance uniform vec3 tint = vec3(0.0);
instance uniform float seed = 0.0;

varying vec3 at;

void vertex() {
	at = VERTEX;
}

void fragment() {
	float facing = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	// Our own stand-in for the original 'explosion' texture: hot blotches with flame streaks
	// running out from the middle.
	vec3 dir = normalize(at);
	float streak = blast_fbm(dir * 3.5 + vec3(seed, seed * 1.3, -seed));
	float blotch = blast_fbm(at * 2.4 + vec3(-seed, seed * 0.7, seed * 2.1));
	float fire = clamp(streak * blotch * 3.2 - 0.15, 0.0, 1.0);
	float body = smoothstep(0.05, 0.8, facing) * (0.15 + 1.1 * fire * fire);
	// The original drew this in plain (0–1) colour, so a hot core saturates to yellow-white and the
	// rim stays orange; clip each layer the same way before our tone mapping.
	ALBEDO = min(tint * body, vec3(1.2));
}
