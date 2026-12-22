// Small value noise shared by the blast shaders (ExplosionLook).
float blast_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float blast_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(blast_hash(i), blast_hash(i + vec3(1.0, 0.0, 0.0)), f.x),
			mix(blast_hash(i + vec3(0.0, 1.0, 0.0)), blast_hash(i + vec3(1.0, 1.0, 0.0)), f.x), f.y),
		mix(mix(blast_hash(i + vec3(0.0, 0.0, 1.0)), blast_hash(i + vec3(1.0, 0.0, 1.0)), f.x),
			mix(blast_hash(i + vec3(0.0, 1.0, 1.0)), blast_hash(i + vec3(1.0, 1.0, 1.0)), f.x), f.y), f.z);
}

float blast_fbm(vec3 p) {
	float value = 0.0;
	float amount = 0.5;
	for (int i = 0; i < 4; i++) {
		value += amount * blast_noise(p);
		p *= 2.03;
		amount *= 0.5;
	}
	return value;
}
