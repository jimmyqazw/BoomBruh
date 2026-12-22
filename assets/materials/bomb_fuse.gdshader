shader_type spatial;
render_mode cull_disabled;
// A bomb model's own look (its imported StandardMaterial3D, copied by BombFuse) with the fuse cut
// back as it burns: the cord leaves the cap at `fuse_base` and runs up and then sideways (+x), so
// height above the cap plus sideways distance grows from the cap to the tip.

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

varying vec3 model_at;

void vertex() {
	model_at = VERTEX;
	if (VERTEX.y > fuse_base) {
		vec3 root = vec3(0.0, fuse_base, 0.0);
		VERTEX = root + (VERTEX - root) * fuse_scale;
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
}
