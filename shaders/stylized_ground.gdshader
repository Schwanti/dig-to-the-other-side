shader_type spatial;
render_mode cull_disabled;

// Stilisierter Boden: Ein Foto-Texturpaar (Farbe und Relief) wird in Weltkoordinaten
// von drei Seiten aufgetragen (triplanar). Die Farbe des Fotos wird nur als Helligkeit
// genutzt, in wenige Stufen eingeteilt und auf die Farben der Schicht gelegt.
// So bleibt das Relief der echten Oberfläche, die Farben passen aber zum Low-Poly-Stil.

uniform sampler2D albedo_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec4 col_dark : source_color = vec4(0.25, 0.17, 0.11, 1.0);
uniform vec4 col_base : source_color = vec4(0.45, 0.31, 0.2, 1.0);
uniform vec4 col_light : source_color = vec4(0.66, 0.5, 0.34, 1.0);
uniform float tex_scale = 0.5;        // Wiederholungen pro Meter
uniform float lum_mid = 0.4;          // mittlere Helligkeit des Fotos
uniform float contrast = 2.2;
uniform float bands = 4.0;            // Farbstufen
uniform float normal_strength = 1.0;
uniform float strata = 0.06;          // waagerechte Gesteinsbänder
uniform float roughness_value = 0.95;
// Versatz der Höhe, wenn der Nullpunkt der Welt verschoben ist (siehe Look.set_origin)
uniform float tex_shift = 0.0;        // in Wiederholungen der Textur, 0 bis 1
uniform float band_shift = 0.0;       // im Bogenmaß der Gesteinsbänder

varying vec3 wpos;
varying vec3 wnorm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnorm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

vec3 tangent_normal(vec2 uv) {
	vec2 rg = texture(normal_tex, uv).rg * 2.0 - 1.0;
	rg *= normal_strength;
	return vec3(rg, sqrt(max(0.0, 1.0 - dot(rg, rg))));
}

void fragment() {
	vec3 n = normalize(FRONT_FACING ? wnorm : -wnorm);
	vec3 w = pow(abs(n), vec3(4.0));
	w /= (w.x + w.y + w.z);
	vec3 p = wpos * tex_scale;
	p.y -= tex_shift;

	vec2 uvx = p.zy;
	vec2 uvy = p.xz;
	vec2 uvz = p.xy;

	// Helligkeit aus dem Foto
	vec3 cx = texture(albedo_tex, uvx).rgb;
	vec3 cy = texture(albedo_tex, uvy).rgb;
	vec3 cz = texture(albedo_tex, uvz).rgb;
	vec3 c = cx * w.x + cy * w.y + cz * w.z;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	float l = clamp(0.5 + (lum - lum_mid) * contrast, 0.0, 1.0);

	// In weiche Stufen einteilen
	float s = l * bands;
	float q = (floor(s) + smoothstep(0.35, 0.65, fract(s))) / bands;
	vec3 col = q < 0.5 ? mix(col_dark.rgb, col_base.rgb, q * 2.0) : mix(col_base.rgb, col_light.rgb, q * 2.0 - 1.0);

	// Leichte waagerechte Bänder, damit man an der Wand die Schichtung sieht
	float band = sin(wpos.y * 2.3 - band_shift + sin(wpos.x * 0.9 + wpos.z * 0.7) * 1.2);
	col *= 1.0 + strata * step(0.55, band) - strata * step(band, -0.7);
	ALBEDO = col;
	ROUGHNESS = roughness_value;

	// Relief, triplanar (Whiteout-Mischung) in Welt- und dann in Kamerakoordinaten
	vec3 tx = tangent_normal(uvx);
	vec3 ty = tangent_normal(uvy);
	vec3 tz = tangent_normal(uvz);
	tx = vec3(tx.xy + n.zy, abs(tx.z) * n.x);
	ty = vec3(ty.xy + n.xz, abs(ty.z) * n.y);
	tz = vec3(tz.xy + n.xy, abs(tz.z) * n.z);
	vec3 wn = normalize(tx.zyx * w.x + ty.xzy * w.y + tz.xyz * w.z);
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
}
