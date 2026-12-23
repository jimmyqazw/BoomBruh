shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, shadows_disabled;
// One soft, torn billboard puff of a blast: it starts as fire and cools into thin smoke over its life
// (INSTANCE_CUSTOM.y is the particle's age share). Soft against the ground (depth fade). `ice` turns
// it to a cold blue burst.
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec4 smoke_color : source_color = vec4(0.12, 0.11, 0.1, 1.0);
uniform vec3 fire_hot = vec3(1.0, 0.66, 0.3);
uniform vec3 fire_cool = vec3(1.0, 0.22, 0.03);
/// Age share at which the fire has cooled to smoke (0 = smoke only).
uniform float fire_end = 0.3;
uniform float fire_strength = 6.0;
uniform float softness = 0.5;
uniform float tear = 0.9;
instance uniform float ice = 0.0;

varying vec4 tone;
varying float phase;
varying float rnd;

void vertex() {
	tone = COLOR;
	phase = INSTANCE_CUSTOM.y;
	rnd = fract(float(INSTANCE_ID) * 0.6180339);
	mat4 face = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	float size = length(MODEL_MATRIX[0].xyz);
	float spin = INSTANCE_CUSTOM.x;
	mat4 turn = mat4(vec4(cos(spin), -sin(spin), 0.0, 0.0), vec4(sin(spin), cos(spin), 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
	MODELVIEW_MATRIX = VIEW_MATRIX * face * mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0),
		vec4(0.0, 0.0, size, 0.0), vec4(0.0, 0.0, 0.0, 1.0)) * turn;
	MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
}

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p) * 2.0;
	float n = blast_fbm(vec3(UV * 3.2 + rnd * 17.0, phase * 1.8 + rnd * 5.0));
	float fine = blast_fbm(vec3(UV * 7.0 - rnd * 9.0, phase * 2.5));
	float shape = 1.0 - smoothstep(0.25, 1.0, r + (n - 0.5) * tear);
	shape *= smoothstep(0.15, 0.55, n + fine * 0.35 + (1.0 - r) * 0.35);
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float scene_z = -view.z / view.w;
	float soft = clamp((scene_z + VERTEX.z) / softness, 0.0, 1.0);
	float heat = fire_end <= 0.0 ? 0.0 : 1.0 - smoothstep(0.0, fire_end, phase + (n - 0.5) * 0.25);
	heat *= clamp(1.8 - r * 0.6, 0.0, 1.0);
	vec3 fire = mix(fire_cool, fire_hot, smoothstep(0.35, 0.95, heat + fine * 0.2));
	fire = mix(fire, vec3(0.35, 0.6, 1.0), ice);
	// Burning gas shows only its own glow (no sunlight on it); it turns to lit smoke as it cools.
	ALBEDO = smoke_color.rgb * tone.rgb * (0.75 + 0.4 * n) * (1.0 - heat);
	EMISSION = fire * heat * heat * fire_strength * (0.55 + 0.9 * fine);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	ALPHA = clamp(shape * tone.a * soft * smoke_color.a, 0.0, 1.0);
}
