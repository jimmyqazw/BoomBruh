shader_type canvas_item;
// A piece of cloth for menus (T-714): rounded, padded, with a woven pattern like the toys' clothes, a sewn seam that
// runs evenly round it whatever its size, and a soft shadow under it. RoomStyle.dress() fills the numbers in; the
// colour is the style box's, so a button's states only change that. Everything is in pixels.

uniform vec2 extent = vec2(100.0, 40.0);
uniform float margin = 10.0;                 // how far the style box draws past the control, for its shadow
uniform vec4 corners = vec4(14.0);           // top left, top right, bottom right, bottom left
uniform sampler2D weave : repeat_enable, filter_linear_mipmap;    // red: lighter or darker, green and blue: slope
uniform float weave_size = 128.0;
uniform float weave_depth = 0.25;
uniform float puff = 7.0;                    // width of the rounded edge
uniform vec4 thread : source_color = vec4(0.93, 0.87, 0.74, 0.0);
uniform float seam = 6.0;                    // how far in the seam runs
uniform float shadow = 0.45;
uniform vec4 ring : source_color = vec4(0.0);    // a cord round the edge: focus, or the picked player

const vec2 SUN = vec2(-0.55, -0.83);

float hash(vec2 at) {
	vec3 p = fract(vec3(at.xyx) * 0.1031);
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float noise(vec2 at) {
	vec2 cell = floor(at);
	vec2 in_cell = fract(at);
	in_cell = in_cell * in_cell * (3.0 - 2.0 * in_cell);
	return mix(mix(hash(cell), hash(cell + vec2(1.0, 0.0)), in_cell.x),
		mix(hash(cell + vec2(0.0, 1.0)), hash(cell + vec2(1.0, 1.0)), in_cell.x), in_cell.y);
}

float edge(vec2 at, vec2 reach, float r) {
	vec2 q = abs(at) - reach + r;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

// Length along the seam from the middle of its side, x: folded to one quarter, y: that quarter's whole length.
vec2 along_seam(vec2 at, vec2 reach, float r) {
	vec2 a = abs(at);
	vec2 flat_part = max(reach - r, vec2(0.0));
	float bend = r * PI * 0.5;
	float whole = flat_part.x + bend + flat_part.y;
	vec2 q = a - flat_part;
	if (q.x > 0.0 && q.y > 0.0) {
		return vec2(flat_part.x + r * atan(q.x, q.y), whole);
	}
	return vec2(q.y - r > q.x - r ? a.x : flat_part.x + bend + flat_part.y - a.y, whole);
}

void fragment() {
	vec4 dye = COLOR;
	vec2 at = UV * (extent + 2.0 * margin) - margin;
	vec2 half_size = extent * 0.5;
	vec2 from_middle = at - half_size;
	float r = from_middle.x < 0.0 ? (from_middle.y < 0.0 ? corners.x : corners.w) : (from_middle.y < 0.0 ? corners.y : corners.z);
	r = min(r, min(half_size.x, half_size.y));
	float d = edge(from_middle, half_size, r);

	// Cut cloth: the edge is only a little uneven.
	float shape = d + 0.5 - noise(at * 0.35) * 0.9;

	vec3 grain = texture(weave, at / weave_size).rgb * 2.0 - 1.0;
	float tone = 1.0 + grain.r * weave_depth + dot(grain.gb, SUN) * weave_depth * 0.8;
	tone += (noise(at / 60.0) - 0.5) * 0.10;
	// The padded edge: lit from the top left, dark at the bottom right.
	float rim = clamp(1.0 + d / puff, 0.0, 1.0);
	vec2 out_way = normalize(vec2(edge(from_middle + vec2(1.0, 0.0), half_size, r) - edge(from_middle - vec2(1.0, 0.0), half_size, r),
		edge(from_middle + vec2(0.0, 1.0), half_size, r) - edge(from_middle - vec2(0.0, 1.0), half_size, r)) + vec2(0.0001));
	tone += rim * rim * (dot(out_way, SUN) * 0.30 - 0.12);
	vec3 cloth = dye.rgb * max(tone, 0.0);

	if (thread.a > 0.0) {
		float r_seam = max(r - seam, 1.0);
		vec2 reach = half_size - seam;
		float off = abs(edge(from_middle, reach, r_seam));
		vec2 run = along_seam(from_middle, reach, r_seam);
		float stitch = run.y / max(round(run.y / 10.0), 1.0);
		float beside = abs(fract(run.x / stitch + 0.5) - 0.5) * stitch;
		float dash = length(vec2(max(beside - 2.1, 0.0), off));
		cloth *= 1.0 - 0.14 * thread.a * exp(-off * off / 9.0);                              // the seam pulls the cloth in
		cloth *= 1.0 - 0.30 * thread.a * smoothstep(3.0, 1.0, length(vec2(max(beside - 2.1, 0.0), off - 0.6)));
		float twist = 0.88 + 0.16 * sin((run.x + off * 1.5) * 2.4);
		cloth = mix(cloth, thread.rgb * twist, thread.a * smoothstep(1.55, 0.65, dash));
	}
	if (ring.a > 0.0) {
		float cord = abs(d + 2.0);
		float twist = 0.86 + 0.20 * sin((at.x - at.y) * 0.9);
		cloth = mix(cloth, ring.rgb * twist * (1.0 - 0.05 * cord * cord), ring.a * smoothstep(3.0, 2.0, cord));
	}

	float body = smoothstep(0.7, -0.7, shape);
	float under = edge(from_middle - vec2(0.0, 3.0), half_size, r);
	float dark = shadow * smoothstep(margin * 0.75, -2.0, under);
	float cover = body * dye.a;
	float alpha = cover + dark * (1.0 - body) * dye.a;
	COLOR = vec4(mix(vec3(0.07, 0.04, 0.025), cloth, alpha > 0.0 ? cover / alpha : 0.0), alpha);
}
