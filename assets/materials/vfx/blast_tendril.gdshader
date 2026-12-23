shader_type spatial;
render_mode unshaded, blend_premul_alpha, depth_draw_never, cull_disabled, shadows_disabled;
// The original smoke tendrils: a ribbon of slices, eroded by a smoke texture. Per vertex:
// COLOR.rgb = glow from the blast light, COLOR.a = brightness (shading), UV2.x = fade,
// UV2.y = erode. As in the original shader: colour (7 × glow + 0.4) × brightness, alpha 0.4,
// premultiplied, cut by smoothstep(erode, 1, texture).
#include "res://assets/materials/vfx/blast_noise.gdshaderinc"

uniform vec3 tint = vec3(1.0);
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
/// Fades the smoke out where it meets a surface (metres), so it never looks cut off by the floor.
uniform float softness = 0.6;

void fragment() {
	float fade = UV2.x;
	float erode = UV2.y;
	// Our own smoke texture: soft billows along the ribbon, thinner at its edges.
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	float billow = blast_fbm(vec3(UV.x * 3.0, UV.y * 5.0, UV.y * 0.9));
	float wisp = blast_fbm(vec3(UV.x * 7.0 + 3.1, UV.y * 11.0, 1.7));
	float smoke = clamp((billow * 1.9 - 0.2) * (0.8 + 0.45 * wisp), 0.0, 1.0);
	smoke *= smoothstep(0.0, 0.4, across);
	float cut = smoothstep(erode, 1.0, smoke);
	float depth = textureLod(depth_tex, SCREEN_UV, 0.0).r;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	cut *= clamp((-view.z / view.w + VERTEX.z) / softness, 0.0, 1.0);
	vec3 color = (7.0 * COLOR.rgb + vec3(0.4) * tint) * COLOR.a;
	ALBEDO = color * fade * cut;
	ALPHA = 0.4 * fade * cut;
}
