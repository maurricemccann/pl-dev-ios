#include <metal_stdlib>
#include <RealityKit/RealityKit.h>
using namespace metal;

// The two hero looks that need a shader (merged spec, Still to build 1). Numbers from glyph-look.js, the looks he crowned on the
// material board. Kintsugi reads the rest pose from uv0, which PLWHeroFigure writes when the look is first worn (his v4 has no UVs).

static float plw_h3(float3 p) { p = fract(p * 0.3183099 + 0.1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }

static float plw_vn(float3 x) {
    float3 i = floor(x), f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(plw_h3(i), plw_h3(i + float3(1, 0, 0)), f.x), mix(plw_h3(i + float3(0, 1, 0)), plw_h3(i + float3(1, 1, 0)), f.x), f.y),
               mix(mix(plw_h3(i + float3(0, 0, 1)), plw_h3(i + float3(1, 0, 1)), f.x), mix(plw_h3(i + float3(0, 1, 1)), plw_h3(i + float3(1, 1, 1)), f.x), f.y), f.z);
}

static float plw_fbm(float3 p) {
    float a = 0.5, s = 0.0;
    for (int i = 0; i < 4; i++) { s += a * plw_vn(p); p *= 2.03; a *= 0.5; }
    return s;
}

// Distance to the nearest cell point, and how much nearer it is than the second: small on a cell edge, which is a seam.
static float plw_seam(float3 p) {
    float3 i = floor(p), f = fract(p);
    float d1 = 8.0, d2 = 8.0;
    for (int z = -1; z <= 1; z++) for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) {
        float3 g = float3(x, y, z);
        float3 o = float3(plw_h3(i + g), plw_h3(i + g + 11.3), plw_h3(i + g + 27.1));
        float d = length(g + o - f);
        if (d < d1) { d2 = d1; d1 = d; } else if (d < d2) { d2 = d; }
    }
    return d2 - d1;
}

// Kintsugi: cream glaze, the breaks mended in gold.
[[visible]] void plwKintsugi(realitykit::surface_parameters params) {
    float2 uv = params.geometry().uv0();
    float3 P = float3(uv.x, uv.y, 0.0);
    float3 w = P + 0.35 * (float3(plw_fbm(P * 2.3), plw_fbm(P * 2.3 + 5.0), plw_fbm(P * 2.3 + 9.0)) - 0.5);
    float seam = 1.0 - smoothstep(0.0, 0.05, plw_seam(w * 9.0));
    float3 col = mix(float3(0.86, 0.83, 0.76), float3(0.95, 0.66, 0.2), seam);
    params.surface().set_base_color(half3(col));
    params.surface().set_roughness(mix(0.18, 0.22, seam));
    params.surface().set_metallic(seam);
    params.surface().set_clearcoat(0.6 * (1.0 - seam));
    params.surface().set_clearcoat_roughness(0.1);
}

// Toon: three flat bands of his pink and an ink line where the surface turns away from the eye.
[[visible]] void plwToon(realitykit::surface_parameters params) {
    float3 N = normalize(params.geometry().normal());
    float3 V = normalize(params.geometry().view_direction());
    float d = dot(N, normalize(float3(0.4, 0.8, 0.45))) * 0.5 + 0.5;
    float band = d < 0.35 ? 0.35 : (d < 0.62 ? 0.67 : 1.0);
    float3 col = float3(0.87, 0.16, 0.21) * band;   // 0xf0707f in linear light
    if (abs(dot(N, V)) < 0.24) { col = float3(0.003); }
    params.surface().set_emissive_color(half3(col));
}

// Fur: one shell of fuzzy's coat. Round strands on the rest-pose grid (uv0, written by growFur), thinner toward the tip; about one
// cell in eight grows nothing. The shell's place from skin (0) to tip (1) arrives in the custom value, its colour in the tint.
[[visible]] void plwFur(realitykit::surface_parameters params) {
    float t = params.uniforms().custom_parameter().x;
    float2 q = params.geometry().uv0() * 260.0;
    float2 c = floor(q);
    float2 o = float2(plw_h3(float3(c.x, c.y, 0.0)), plw_h3(float3(c.x, c.y, 7.1))) * 0.5 + 0.25;
    if (length(fract(q) - o) > 0.42 * (1.0 - t * 0.85) || plw_h3(float3(c.x, c.y, 1.7)) < 0.12) { discard_fragment(); }
    params.surface().set_base_color(half3(params.material_constants().base_color_tint()));
    params.surface().set_roughness(1.0);
}
