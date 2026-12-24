shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// The shield around a character (StatusLook): a clear purple ball, denser toward its rim, with faint
// honeycomb lines and a band of light that runs over it. `hit` lights it up, `strength` fades it.
instance uniform float strength = 1.0;
instance uniform float hit = 0.0;
uniform vec3 deep : source_color = vec3(0.36, 0.08, 0.85);
uniform vec3 bright : source_color = vec3(0.80, 0.50, 1.0);

varying vec3 at;

void vertex() {
	at = VERTEX;
}

// Distance to the nearest edge of a hexagon, 0 on the edge.
float hexagon(vec2 p) {
	const vec2 cell = vec2(1.0, 1.7320508);
	vec2 a = mod(p, cell) - cell * 0.5;
	vec2 b = mod(p - cell * 0.5, cell) - cell * 0.5;
	vec2 q = abs(dot(a, a) < dot(b, b) ? a : b);
	return 0.5 - max(q.x, dot(q, vec2(0.5, 0.8660254)));
}

void fragment() {
	vec3 dir = normalize(at);
	float rim = 1.0 - abs(dot(normalize(NORMAL), VIEW));
	float edge = pow(rim, 2.6);
	// The honeycomb is laid on from the side the surface faces most, fading between the sides.
	vec3 side = pow(abs(dir), vec3(8.0));
	side /= side.x + side.y + side.z;
	vec3 p = dir * 4.5 + vec3(0.0, TIME * 0.12, 0.0);
	float line = (1.0 - smoothstep(0.0, 0.06, hexagon(p.zy))) * side.x
		+ (1.0 - smoothstep(0.0, 0.06, hexagon(p.xz))) * side.y
		+ (1.0 - smoothstep(0.0, 0.06, hexagon(p.xy))) * side.z;
	float sweep = pow(0.5 + 0.5 * sin(dir.y * 5.0 - TIME * 2.2 + dir.x * 1.5), 6.0);
	float back = FRONT_FACING ? 1.0 : 0.45;
	float light = clamp(edge + line * (0.25 + 0.6 * sweep) + 0.12 * sweep + hit * 0.6, 0.0, 1.0);
	ALBEDO = mix(deep, bright, light) * (1.0 + 0.5 * light + hit);
	ALPHA = clamp((0.13 + 0.62 * edge + 0.22 * line * (0.4 + sweep) + 0.07 * sweep + 0.22 * hit) * back, 0.0, 0.9) * strength;
}
