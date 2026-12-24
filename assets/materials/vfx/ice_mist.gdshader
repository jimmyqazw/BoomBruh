shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Cold mist rolling out over the ground from an ice bomb (IceBlast), densest at its front. `age` runs from 0 to 1.
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

instance uniform float age = 0.0;
instance uniform float seed = 0.0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float far = length(p);
	if (far > 1.0) {
		discard;
	}
	float puff = blast_fbm(vec3(p * 3.2 + vec2(seed), age * 1.5));
	float wisp = blast_noise(vec3(p * 9.0 - vec2(seed), age * 2.0));
	float front = smoothstep(0.15, 0.72, far) * (1.0 - smoothstep(0.72, 1.0, far + (puff - 0.45) * 0.5));
	float inside = 0.35 * (1.0 - smoothstep(0.3, 0.8, far));
	float thick = (front + inside) * smoothstep(0.12 + 0.35 * age, 0.75, puff * 1.35 + wisp * 0.25);
	ALBEDO = mix(vec3(0.16, 0.46, 0.85), vec3(0.62, 0.88, 1.05), clamp(puff * puff * 2.2, 0.0, 1.0));
	ALPHA = clamp(thick * 0.6, 0.0, 0.42) * (1.0 - smoothstep(0.35, 1.0, age));
}
