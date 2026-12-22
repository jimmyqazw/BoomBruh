shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, skip_vertex_transform;
// A fuse spark drawn as a short hot streak along its flight (the particle's Y axis, which the
// emitter aligns to its velocity), always turned to face the camera. Colour from the emitter's ramp.

uniform float width = 0.022;

void vertex() {
	vec3 axis = MODEL_MATRIX[1].xyz;
	float size = max(length(axis), 0.0001);
	vec3 along = axis / size;
	vec3 center = MODEL_MATRIX[3].xyz;
	vec3 to_cam = normalize(INV_VIEW_MATRIX[3].xyz - center);
	vec3 side = cross(along, to_cam);
	side = length(side) > 0.001 ? normalize(side) : INV_VIEW_MATRIX[0].xyz;
	vec3 world = center + along * VERTEX.y * size + side * VERTEX.x * width * 2.0 * size;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	// Brightest at the head (UV.y 0 is the quad's top, the leading end), fading down the tail.
	float tail = 1.0 - UV.y;
	float shape = smoothstep(0.0, 0.6, across) * mix(0.15, 1.0, tail * tail);
	ALBEDO = COLOR.rgb * shape * 2.0;
	ALPHA = COLOR.a * shape;
}
