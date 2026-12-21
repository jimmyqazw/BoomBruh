shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// The cloth of a flag (T-522). The model is flat; the vertex shader lays it on the grid of points that
// scripts/components/flag_cloth.gd moves, as a smooth surface through them, so every quality folds the same way.

const int COLUMNS = 8;
const int ROWS = 5;

uniform vec3 points[40];
// Of the flat model, metres: x width, y height, z the height of its lower edge.
uniform vec3 cloth_size = vec3(1.0, 0.66667, 0.79167);
uniform sampler2D albedo_map : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D normal_map : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform float normal_depth : hint_range(0.0, 2.0) = 1.0;

vec3 in_row(int column, int row) {
	int c = clamp(column, 0, COLUMNS - 1);
	vec3 p = points[row * COLUMNS + c];
	// Past an edge the cloth goes straight on.
	if (column < 0) {
		return 2.0 * p - points[row * COLUMNS + 1];
	}
	if (column >= COLUMNS) {
		return 2.0 * p - points[row * COLUMNS + COLUMNS - 2];
	}
	return p;
}

vec3 grid(int column, int row) {
	if (row < 0) {
		return 2.0 * in_row(column, 0) - in_row(column, 1);
	}
	if (row >= ROWS) {
		return 2.0 * in_row(column, ROWS - 1) - in_row(column, ROWS - 2);
	}
	return in_row(column, row);
}

// Catmull-Rom: the weights of four neighbours, and of the slope there.
vec4 weights(float t) {
	return 0.5 * vec4(t * (t * (2.0 - t) - 1.0), t * t * (3.0 * t - 5.0) + 2.0, t * (t * (4.0 - 3.0 * t) + 1.0), t * t * (t - 1.0));
}

vec4 slopes(float t) {
	return 0.5 * vec4(t * (4.0 - 3.0 * t) - 1.0, t * (9.0 * t - 10.0), t * (8.0 - 9.0 * t) + 1.0, t * (3.0 * t - 2.0));
}

void vertex() {
	vec2 at = clamp(vec2(VERTEX.x / cloth_size.x, (VERTEX.y - cloth_size.z) / cloth_size.y), 0.0, 1.0) * vec2(float(COLUMNS - 1), float(ROWS - 1));
	ivec2 cell = min(ivec2(at), ivec2(COLUMNS - 2, ROWS - 2));
	vec2 t = at - vec2(cell);
	vec4 wx = weights(t.x);
	vec4 wy = weights(t.y);
	vec4 sx = slopes(t.x);
	vec4 sy = slopes(t.y);
	vec3 place = vec3(0.0);
	vec3 along = vec3(0.0);
	vec3 up = vec3(0.0);
	for (int j = 0; j < 4; j++) {
		vec3 row_place = vec3(0.0);
		vec3 row_along = vec3(0.0);
		for (int i = 0; i < 4; i++) {
			vec3 p = grid(cell.x + i - 1, cell.y + j - 1);
			row_place += p * wx[i];
			row_along += p * sx[i];
		}
		place += row_place * wy[j];
		along += row_along * wy[j];
		up += row_place * sy[j];
	}
	vec3 face = cross(along, up);
	face = dot(face, face) > 1e-10 ? normalize(face) : vec3(0.0, 0.0, 1.0);
	along = dot(along, along) > 1e-10 ? normalize(along) : vec3(1.0, 0.0, 0.0);
	vec3 side = cross(face, along);
	vec3 flat_normal = NORMAL;
	VERTEX = place + face * VERTEX.z;
	NORMAL = normalize(along * flat_normal.x + side * flat_normal.y + face * flat_normal.z);
	TANGENT = along * (flat_normal.z < 0.0 ? -1.0 : 1.0);
	BINORMAL = cross(NORMAL, TANGENT);
}

void fragment() {
	ALBEDO = texture(albedo_map, UV).rgb;
	NORMAL_MAP = texture(normal_map, UV).rgb;
	NORMAL_MAP_DEPTH = normal_depth;
	ROUGHNESS = 0.92;
	SPECULAR = 0.2;
}
