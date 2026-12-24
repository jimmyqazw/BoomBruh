shader_type spatial;
render_mode cull_back, shadows_disabled;
// Ice crystals (IceBlast's spikes and BlastDebris' splinters): deep blue at the foot, near white at the tip, glassy edges.
varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.0);
	vec3 ice = mix(vec3(0.02, 0.20, 0.70), vec3(0.36, 0.76, 1.0), smoothstep(0.0, 0.85, height));
	ALBEDO = ice;
	ROUGHNESS = 0.12;
	SPECULAR = 0.8;
	EMISSION = ice * 0.22 + vec3(0.55, 0.85, 1.0) * rim * 0.3;
}
