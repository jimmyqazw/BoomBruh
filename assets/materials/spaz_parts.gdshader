shader_type spatial;
// Moves each vertex with the rigid body of its part (see spaz_visual.gd) and paints the character's theme
// (ThemeManager): a main and a second colour, a cloth pattern, a finish and a rim light.

uniform sampler2D pose : filter_nearest, repeat_disable;
uniform sampler2D albedo_map : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;
uniform float specular_value : hint_range(0.0, 1.0) = 0.5;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;
// Off: drawn where its node stands (previews), without the pose texture.
uniform bool posed = true;
// 0 keeps the character's own colours. mask_map: red takes the main colour, green the second one.
uniform float recolor : hint_range(0.0, 1.0) = 0.0;
uniform sampler2D mask_map : hint_default_black;
uniform vec4 primary : source_color = vec4(1.0);
uniform vec4 secondary : source_color = vec4(1.0);
// Mean brightness of both areas in albedo_map: what is lighter or darker than that stays so.
uniform vec2 mask_light = vec2(0.5);
// Red: lighter or darker, green and blue: slope. Laid on in the space of each part, so it moves with the body.
uniform sampler2D pattern_map : repeat_enable, filter_linear_mipmap;
uniform float pattern_strength : hint_range(0.0, 1.0) = 0.0;
uniform float pattern_bump : hint_range(0.0, 2.0) = 0.0;
uniform float pattern_tiles = 4.0;
uniform vec4 rim_color : source_color = vec4(1.0);
uniform float rim_strength : hint_range(0.0, 2.0) = 0.0;
uniform float rim_power : hint_range(0.5, 8.0) = 3.0;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec3 death_tint = vec3(1.0);  // burnt to black when dead (SpazVisual.set_dead_look), linear
uniform float char_amount : hint_range(0.0, 1.0) = 0.0;  // 1 = charcoal: matte, no rim light
// Colour added on top (the original's add_color): the red blink of a hurt character.
uniform vec3 glow = vec3(0.0);

varying vec3 cloth_at;
varying vec3 cloth_normal;
varying mat3 cloth_turn;

void vertex() {
	cloth_at = VERTEX;
	cloth_normal = NORMAL;
	cloth_turn = mat3(1.0);
	if (posed) {
		int part = int(CUSTOM0.x + 0.5);
		vec4 row_x = texelFetch(pose, ivec2(0, part), 0);
		vec4 row_y = texelFetch(pose, ivec2(1, part), 0);
		vec4 row_z = texelFetch(pose, ivec2(2, part), 0);
		vec4 point = vec4(VERTEX, 1.0);
		VERTEX = vec3(dot(row_x, point), dot(row_y, point), dot(row_z, point));
		NORMAL = normalize(vec3(dot(row_x.xyz, NORMAL), dot(row_y.xyz, NORMAL), dot(row_z.xyz, NORMAL)));
		cloth_turn = transpose(mat3(row_x.xyz, row_y.xyz, row_z.xyz));
	}
	cloth_turn = mat3(MODELVIEW_MATRIX) * cloth_turn;
}

void fragment() {
	vec3 paint = texture(albedo_map, UV).rgb * tint.rgb;
	float cloth = 0.0;
	if (recolor > 0.0) {
		vec2 area = texture(mask_map, UV).rg;
		vec2 shade = min(vec2(dot(paint, vec3(0.2126, 0.7152, 0.0722))) / max(mask_light, vec2(0.01)), vec2(1.8));
		vec3 dyed = paint * max(1.0 - area.r - area.g, 0.0) + primary.rgb * shade.r * area.r + secondary.rgb * shade.g * area.g;
		paint = mix(paint, dyed, recolor);
		cloth = min(area.r + area.g, 1.0) * recolor;
	}
	if (pattern_strength > 0.0 && cloth > 0.0) {
		// From three sides, by how much the surface faces each.
		vec3 side = pow(abs(normalize(cloth_normal)), vec3(6.0));
		side /= side.x + side.y + side.z;
		vec3 at = cloth_at * pattern_tiles;
		vec3 from_x = texture(pattern_map, at.zy).rgb * 2.0 - 1.0;
		vec3 from_y = texture(pattern_map, at.xz).rgb * 2.0 - 1.0;
		vec3 from_z = texture(pattern_map, at.xy).rgb * 2.0 - 1.0;
		paint *= 1.0 + dot(vec3(from_x.r, from_y.r, from_z.r), side) * pattern_strength * cloth;
		vec3 lean = vec3(0.0, from_x.b, from_x.g) * side.x + vec3(from_y.g, 0.0, from_y.b) * side.y + vec3(from_z.g, from_z.b, 0.0) * side.z;
		NORMAL = normalize(NORMAL + normalize(cloth_turn * vec3(1.0, 0.0, 0.0)) * lean.x * pattern_bump * cloth
			+ normalize(cloth_turn * vec3(0.0, 1.0, 0.0)) * lean.y * pattern_bump * cloth
			+ normalize(cloth_turn * vec3(0.0, 0.0, 1.0)) * lean.z * pattern_bump * cloth);
	}
	paint *= death_tint;
	ALBEDO = mix(paint, vec3(1.0), flash);
	float rim = rim_strength * pow(1.0 - clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0), rim_power);
	EMISSION = vec3(flash * 0.8) + glow + rim_color.rgb * rim * (0.25 + 0.75 * paint) * (1.0 - char_amount);
	ROUGHNESS = mix(roughness_value, 1.0, char_amount);
	SPECULAR = mix(specular_value, 0.05, char_amount);
	METALLIC = metallic_value * cloth;
}
