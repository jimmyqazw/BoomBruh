shader_type canvas_item;
render_mode blend_mul, unshaded;
// The original's vignette (gnode.vignette_inner / vignette_outer): the picture is multiplied by
// `inner` in the middle, easing to `outer` at the corners.

uniform vec3 inner = vec3(1.0);
uniform vec3 outer = vec3(1.0);
uniform float aspect = 1.7778;

void fragment() {
	// Round on screen: the long side reaches further before it darkens.
	vec2 at = (UV - 0.5) * 2.0 * vec2(1.0, 1.0 / max(aspect, 0.1)) * vec2(1.0, 1.25);
	float r = clamp(length(at) / 1.2, 0.0, 1.0);
	float edge = smoothstep(0.25, 1.0, r);
	COLOR = vec4(mix(inner, outer, edge * edge * (3.0 - 2.0 * edge)), 1.0);
}
