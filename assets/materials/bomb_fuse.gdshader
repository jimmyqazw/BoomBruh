shader_type spatial;
render_mode cull_disabled;
// A bomb model's own look (its imported StandardMaterial3D, copied by BombFuse) with the fuse cut
// back as it burns: the cord leaves the cap at `fuse_base` and runs up and then sideways (+x), so
// height above the cap plus sideways distance grows from the cap to the tip.
// A metal shell (shell_metal > 0, the basic bomb) is polished iron: the arenas draw no reflections
// (ArenaLook turns them off), so it reflects a painted sky-and-ground of its own, brightest at
// grazing angles, with the sun's highlight from the light itself.

uniform sampler2D albedo_tex : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 albedo_color : source_color = vec4(1.0);
uniform bool use_normal = false;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_scale = 1.0;
uniform sampler2D roughness_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 roughness_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float roughness = 1.0;
uniform sampler2D metallic_tex : hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 metallic_channel = vec4(1.0, 0.0, 0.0, 0.0);
uniform float metallic = 0.0;
uniform float specular = 0.5;
// Model-space height where the cord leaves the cap.
instance uniform float fuse_base = 100.0;
// How much of the cord is left, along it (BombFuse.length_left).
instance uniform float fuse_left = 100.0;
// The cord is drawn this many times its modelled size, grown from where it leaves the cap.
instance uniform float fuse_scale = 1.0;
// And this many times longer upwards on top of that (thickness stays).
instance uniform float fuse_stretch = 1.0;
uniform float shell_metal = 0.0;
uniform vec3 shell_tint : source_color = vec3(0.30, 0.31, 0.34);
uniform float shell_roughness = 0.24;
uniform float shell_reflect = 0.7;
uniform vec3 sky_top : source_color = vec3(0.62, 0.70, 0.86);
uniform vec3 sky_horizon : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 ground_color : source_color = vec3(0.22, 0.19, 0.15);

varying vec3 model_at;

float shell_hash(vec3 p) {
	p = fract(p * 0.3183099 + 0.1);
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float shell_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(shell_hash(i), shell_hash(i + vec3(1, 0, 0)), f.x),
			mix(shell_hash(i + vec3(0, 1, 0)), shell_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(shell_hash(i + vec3(0, 0, 1)), shell_hash(i + vec3(1, 0, 1)), f.x),
			mix(shell_hash(i + vec3(0, 1, 1)), shell_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

vec3 shell_env(vec3 r) {
	vec3 sky = mix(sky_horizon, sky_top, pow(clamp(r.y, 0.0, 1.0), 0.45));
	// A soft bright window up behind the viewer's shoulder: the gleam that sells polished metal.
	float window = smoothstep(0.82, 0.97, dot(r, normalize(vec3(-0.35, 0.8, 0.45))));
	sky += vec3(1.6) * window;
	vec3 ground = mix(sky_horizon * 0.55, ground_color, clamp(-r.y * 4.0, 0.0, 1.0));
	return r.y >= 0.0 ? sky : ground;
}

void vertex() {
	model_at = VERTEX;
	if (VERTEX.y > fuse_base) {
		vec3 root = vec3(0.0, fuse_base, 0.0);
		vec3 off = (VERTEX - root) * fuse_scale;
		off.y *= fuse_stretch;
		VERTEX = root + off;
	}
}

void fragment() {
	if (model_at.y > fuse_base && model_at.y - fuse_base + max(model_at.x, 0.0) > fuse_left) {
		discard;
	}
	vec4 paint = texture(albedo_tex, UV) * albedo_color;
	ALBEDO = paint.rgb;
	ROUGHNESS = roughness * dot(texture(roughness_tex, UV), roughness_channel);
	METALLIC = metallic * dot(texture(metallic_tex, UV), metallic_channel);
	SPECULAR = specular;
	if (use_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
		NORMAL_MAP_DEPTH = normal_scale;
	}
	float metal = model_at.y > fuse_base ? 0.0 : shell_metal;
	if (metal > 0.0) {
		// Hammered, slightly worn iron: the polish varies in patches.
		float wear = shell_noise(model_at * 22.0) * 0.6 + shell_noise(model_at * 61.0) * 0.4;
		vec3 iron = shell_tint * mix(paint.rgb * 2.2 + 0.25, vec3(1.0), 0.4);
		ALBEDO = mix(ALBEDO, iron, metal);
		METALLIC = mix(METALLIC, 1.0, metal);
		ROUGHNESS = mix(ROUGHNESS, shell_roughness * (0.7 + 0.8 * wear), metal);
		SPECULAR = 0.5;
		vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
		vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
		vec3 r = reflect(-v, n);
		float facing = clamp(dot(n, v), 0.0, 1.0);
		vec3 f0 = iron;
		vec3 fresnel = f0 + (vec3(1.0) - f0) * pow(1.0 - facing, 5.0);
		float blur = 0.75 + 0.25 * wear;
		EMISSION = shell_env(r) * fresnel * shell_reflect * blur * metal;
	}
}
