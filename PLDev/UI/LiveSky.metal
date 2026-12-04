#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Live sky (spec `Plans/SPEC — PL DEV LIVE SKY GROUND (S361).md`, his ruling 12-04: "do like Apple's sky wallpaper", "generated or
// live feed with curves on top"): a sky drawn live from the real sun and the real weather. Zenith to horizon gradient (colours from
// PLDevCore `SunSky.sky`), the sun's glow and disc where the sun really is, a warm horizon band at dusk, clouds from the real cover,
// greyer and lower in rain and fog, and the darkening over the icon area (`scrim`) that keeps his labels readable.

static float ls_hash(float2 p) { return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }

static float ls_noise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = ls_hash(i), b = ls_hash(i + float2(1.0, 0.0)), c = ls_hash(i + float2(0.0, 1.0)), d = ls_hash(i + float2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

static float ls_fbm(float2 p) {
    float v = 0.0, a = 0.5;
    for (int i = 0; i < 6; i++) { v += a * ls_noise(p); p = p * 2.02 + float2(3.1, 1.7); a *= 0.5; }
    return v;
}

[[ stitchable ]] half4 liveSky(float2 position, half4 color, float2 size, half4 zenith, half4 horizon, float2 sun, float sunAlt,
                               float cloud, float rain, float fog, float scrim, float time) {
    float2 uv = position / size;                     // 0,0 top left
    float horizonY = 0.86;                           // the horizon sits low, behind the dock
    float h = clamp(uv.y / horizonY, 0.0, 1.0);

    // the gradient: zenith at the top, bending toward the horizon colour low down (air is thicker near the horizon)
    float3 col = mix(float3(zenith.rgb), float3(horizon.rgb), pow(h, 2.2));

    // the sun's glow (forward scattering): warm and wide near the horizon, tight and white high up
    float2 d = (uv - sun) * float2(size.x / size.y, 1.0);
    float dist = length(d);
    float low = 1.0 - smoothstep(0.0, 25.0, sunAlt);
    float3 sunCol = mix(float3(1.0, 0.96, 0.88), float3(1.0, 0.62, 0.32), low);
    float up = smoothstep(-6.0, 2.0, sunAlt);
    col += sunCol * (0.55 * exp(-dist * mix(7.0, 3.5, low)) + 0.25 * exp(-dist * 1.6)) * up * (1.0 - 0.7 * cloud);
    col = mix(col, float3(1.0, 0.98, 0.92), smoothstep(0.032, 0.026, dist) * smoothstep(-1.0, 1.0, sunAlt) * (1.0 - cloud));   // the disc

    // dusk: a warm band along the horizon on the sun's side
    float dusk = smoothstep(-10.0, -1.0, sunAlt) * (1.0 - smoothstep(4.0, 12.0, sunAlt));
    float side = exp(-abs(uv.x - sun.x) * 1.4);
    col += float3(0.85, 0.38, 0.22) * dusk * side * smoothstep(0.45, 1.0, h) * 0.6;

    // clouds: two drifting layers; their coverage follows the real cloud cover; lit from the sun's side by day, dark at night
    float2 cp = float2(uv.x * size.x / size.y, uv.y) * float2(2.2, 4.5) + float2(time * 0.004, 0.0);
    float n = ls_fbm(cp) * 0.65 + ls_fbm(cp * 2.3 + float2(time * 0.007, 5.0)) * 0.35;
    float cover = smoothstep(1.0 - cloud * 0.85 - 0.05, 1.0 - cloud * 0.85 + 0.25, n) * step(0.02, cloud);
    float day = smoothstep(-8.0, 6.0, sunAlt);
    float3 cloudLit = mix(float3(0.07, 0.08, 0.11), mix(float3(0.92, 0.62, 0.48), float3(0.93, 0.94, 0.96), smoothstep(2.0, 20.0, sunAlt)), day);
    float3 cloudShade = cloudLit * mix(0.55, 0.78, day);
    float3 cloudCol = mix(cloudShade, cloudLit, smoothstep(0.4, 0.9, n + 0.25 * exp(-dist * 2.0)));
    col = mix(col, cloudCol, cover * (0.6 + 0.35 * cloud) * (1.0 - 0.5 * h * h));

    // rain and fog: the whole sky greys and lowers; rain adds faint slanted streaks
    float grey = dot(col, float3(0.299, 0.587, 0.114));
    col = mix(col, float3(grey) * 0.75, rain * 0.6);
    float streak = smoothstep(0.92, 1.0, ls_noise(float2(uv.x * 90.0 + uv.y * 18.0, uv.y * 3.0 - time * 1.6)));
    col += streak * rain * 0.08;
    col = mix(col, float3(grey) * mix(0.35, 0.85, day), fog * 0.7);

    // the icon area darkens, the top strip behind the title stays bright (the contrast test in SunSkyTests holds this)
    col *= mix(1.0, 1.0 - scrim, smoothstep(0.10, 0.20, uv.y));
    return half4(half3(clamp(col, 0.0, 1.0)), 1.0h);
}
