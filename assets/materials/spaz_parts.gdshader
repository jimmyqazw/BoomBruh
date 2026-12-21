shader_type spatial;
// Moves each vertex with the rigid body of its part (see spaz_visual.gd).

uniform sampler2D pose : filter_nearest, repeat_disable;
uniform sampler2D albedo_map : source_color, hint_default_white;
uniform vec4 tint : source_color = vec4(1.0);
uniform float roughness_value : hint_range(0.0, 1.0) = 0.9;
uniform float flash : hint_range(0.0, 1.0) = 0.0;
// Colour added on top (the original's add_color): the red blink of a hurt character.
uniform vec3 glow = vec3(0.0);

void vertex() {
	int part = int(CUSTOM0.x + 0.5);
	vec4 row_x = texelFetch(pose, ivec2(0, part), 0);
	vec4 row_y = texelFetch(pose, ivec2(1, part), 0);
	vec4 row_z = texelFetch(pose, ivec2(2, part), 0);
	vec4 point = vec4(VERTEX, 1.0);
	VERTEX = vec3(dot(row_x, point), dot(row_y, point), dot(row_z, point));
	NORMAL = normalize(vec3(dot(row_x.xyz, NORMAL), dot(row_y.xyz, NORMAL), dot(row_z.xyz, NORMAL)));
}

void fragment() {
	ALBEDO = texture(albedo_map, UV).rgb * tint.rgb;
	ALBEDO = mix(ALBEDO, vec3(1.0), flash);
	EMISSION = vec3(flash * 0.8) + glow;
	ROUGHNESS = roughness_value;
}
