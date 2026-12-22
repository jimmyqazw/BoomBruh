shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
// Soft, torn smoke, lit by the scene. As a shell (the first second of the blast) or as billboard
// particles (the plume that rises after it): particles take their colour and fade from COLOR.
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

uniform bool particles = false;
uniform vec4 smoke_color : source_color = vec4(0.18, 0.16, 0.15, 1.0);
instance uniform float fade = 1.0;
instance uniform float seed = 0.0;

varying vec3 at;
varying vec4 tone;

void vertex() {
	at = VERTEX;
	tone = vec4(1.0);
	if (particles) {
		// Face the camera, keep the particle's size, turn by its random spin.
		tone = COLOR;
		mat4 face = mat4(INV_VIEW_MATRIX[0], INV_VIEW_MATRIX[1], INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
		float size = length(MODEL_MATRIX[0].xyz);
		float spin = INSTANCE_CUSTOM.x;
		mat4 turn = mat4(vec4(cos(spin), -sin(spin), 0.0, 0.0), vec4(sin(spin), cos(spin), 0.0, 0.0),
			vec4(0.0, 0.0, 1.0, 0.0), vec4(0.0, 0.0, 0.0, 1.0));
		MODELVIEW_MATRIX = VIEW_MATRIX * face * mat4(vec4(size, 0.0, 0.0, 0.0), vec4(0.0, size, 0.0, 0.0),
			vec4(0.0, 0.0, size, 0.0), vec4(0.0, 0.0, 0.0, 1.0)) * turn;
		MODELVIEW_NORMAL_MATRIX = mat3(MODELVIEW_MATRIX);
		at = vec3(VERTEX.xy * 1.5, INSTANCE_CUSTOM.y * 1.5) + MODEL_MATRIX[3].xyz * 1.3;
	} else {
		float lump = blast_fbm(VERTEX * 1.8 + vec3(seed, TIME * 0.6, -seed));
		VERTEX *= 0.8 + 0.4 * lump;
	}
}

void fragment() {
	float wisp = blast_fbm(at * 2.6 + vec3(seed, TIME * 0.35, seed * 0.5));
	float edge;
	if (particles) {
		edge = 1.0 - smoothstep(0.15, 0.5, length(UV - vec2(0.5)));
	} else {
		edge = smoothstep(0.0, 0.6, clamp(dot(NORMAL, VIEW), 0.0, 1.0));
	}
	ALBEDO = smoke_color.rgb * tone.rgb * (0.75 + 0.5 * wisp);
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	float cut = particles ? smoothstep(0.25, 0.75, wisp + edge * 0.35) : smoothstep(0.45, 0.8, wisp) * 0.7;
	ALPHA = clamp(edge * cut * smoke_color.a * tone.a * fade, 0.0, 1.0);
}
